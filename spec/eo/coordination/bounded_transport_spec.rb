# frozen_string_literal: true

require_relative '../../spec_helper'
require_relative '../../../scripts/eo/coordination/server'
require_relative '../../../scripts/eo/coordination/client'

RSpec.describe 'Bounded coordination-library transport' do
  let(:server_class) { EO::Coordination::Transport::Server }
  let(:client_class) { EO::Coordination::Transport::Client }
  let(:frame) { EO::Coordination::Transport::BoundedFrame }
  let(:handshake) { EO::Coordination::Transport::Handshake }

  after do
    @sockets&.each { |socket| socket.close rescue nil }
    @server&.stop
    @worker&.kill
    @listener&.close
  end

  # @param options [Hash] server constructor overrides
  # @return [EO::Coordination::Transport::Server]
  def start_server(**options)
    @server = server_class.new(host: '127.0.0.1', port: 0, registry: nil,
                               auth_token: 'secret', max_frame_bytes: 1024,
                               max_clients: 2, timeout: 0.15, **options)
    expect(@server.start).to be(true)
    @server
  end

  # @return [TCPSocket] connected socket tracked for cleanup
  def connect
    socket = TCPSocket.new('127.0.0.1', @server.port)
    (@sockets ||= []) << socket
    socket
  end

  # @param block [Proc] condition to await within a fixed deadline
  # @return [void]
  def await(&block)
    deadline = frame.now + 1
    until block.call
      raise 'condition timed out' if frame.now >= deadline

      sleep 0.005
    end
  end

  # Read the server's challenge and answer it as a client holding +token+ would.
  #
  # @param socket [TCPSocket]
  # @param body [String] the JSON text of the request
  # @return [Array(String, String)] the challenge and the frame sent
  def prove(socket, body, token: 'secret', nonce: 'c' * 32)
    challenge = JSON.parse(socket.gets)['challenge']
    sent = JSON.dump(nonce: nonce, auth: handshake.mac(token, 'request', challenge, nonce, body), body: body) + "\n"
    socket.write(sent)
    [challenge, sent]
  end

  # A listener that is not the server: it sends +challenge+, takes the
  # client's frame, and answers with +response+.
  #
  # @return [Queue] what the client sent
  def impostor(response, challenge: 'a' * 32)
    received = Queue.new
    @listener = TCPServer.new('127.0.0.1', 0)
    @worker = Thread.new do
      socket = @listener.accept
      socket.write(JSON.dump(challenge: challenge) + "\n") if challenge
      received << socket.gets.to_s
      socket.write(response)
    ensure
      socket&.close
    end
    received
  end

  # @return [Integer] active or reserved client count
  def client_count
    @server.instance_variable_get(:@mutex).synchronize do
      @server.instance_variable_get(:@client_sockets).size
    end
  end

  it 'routes authenticated requests exclusively through the optional handler' do
    handler = spy('request handler')
    allow(handler).to receive(:call).and_return(ok: true, payload: { mode: 'read-only' })
    start_server(request_handler: handler)
    client = client_class.new(host: '127.0.0.1', port: @server.port, auth_token: 'secret', timeout: 0.5)
    expect(client.snapshot).to eq(ok: true, payload: { mode: 'read-only' })
    expect(handler).to have_received(:call).with(command: 'snapshot', auth: 'secret', payload: {})

    denied = client_class.new(host: '127.0.0.1', port: @server.port, auth_token: 'wrong', timeout: 0.5)
    expect(denied.snapshot).to eq(ok: false, error: 'unauthorized')
    expect(handler).to have_received(:call).once
  end

  it 'logs the first wrong token, then one line a minute that counts the rest' do
    logged = []
    stub_const('Lich', Module.new { define_singleton_method(:log) { |text| logged << text } })
    start_server(max_clients: 4)
    refused = -> { logged.grep(/unauthorized/) }
    denied = client_class.new(host: '127.0.0.1', port: @server.port, auth_token: 'wrong', timeout: 0.5)

    5.times { expect(denied.snapshot).to eq(ok: false, error: 'unauthorized') }
    expect(refused.call).to eq(['warning: EO Coordination unauthorized local request rejected'])

    # a minute later
    @server.instance_variable_set(:@refusal_logged, frame.now - server_class::REFUSAL_LOG_SECONDS - 1)
    expect(denied.snapshot).to eq(ok: false, error: 'unauthorized')
    expect(refused.call.last).to eq('warning: EO Coordination 5 unauthorized local requests rejected')
    expect(refused.call.size).to eq(2)
  end

  it 'rejects a frame over the limit, and takes one of exactly the limit' do
    handler = spy('request handler')
    allow(handler).to receive(:call).and_return(ok: true, payload: {})
    start_server(request_handler: handler)
    envelope = ->(body) { JSON.dump(nonce: 'c' * 32, auth: 'f' * 64, body: body) + "\n" }
    pad = 1024 - envelope.call(JSON.dump(command: 'snapshot', payload: { pad: '' })).bytesize

    over = connect
    over.gets
    over.write(envelope.call(JSON.dump(command: 'snapshot', payload: { pad: 'x' * (pad + 1) })))
    expect(over.read).to eq('')

    at_limit = connect
    _, sent = prove(at_limit, JSON.dump(command: 'snapshot', payload: { pad: 'x' * pad }))
    expect(sent.bytesize).to eq(1024)
    expect(JSON.parse(at_limit.read)).to include('auth', 'body')
    expect(handler).to have_received(:call).once
  end

  it 'rejects non-object and excessively nested requests before routing' do
    handler = spy('request handler')
    start_server(request_handler: handler)
    deep = JSON.dump(command: 'snapshot', payload: Array.new(1, [[[[[[[[[[[[[[[[[]]]]]]]]]]]]]]]]]))

    bare = connect
    bare.gets
    bare.write("[]\n")
    expect(JSON.parse(bare.read)).to include('ok' => false)

    ['[]', deep].each do |body|
      socket = connect
      prove(socket, body)
      expect(JSON.parse(socket.read)).not_to include('ok' => true)
    end
    expect(handler).not_to have_received(:call)
  end

  it 'refuses a request that does not prove the whole token' do
    handler = spy('request handler')
    start_server(request_handler: handler)
    body = JSON.dump(command: 'snapshot', payload: {})
    ['secre', 'secret ', 's', ''].each do |token|
      socket = connect
      prove(socket, body, token: token)
      expect(JSON.parse(socket.read)).to eq('ok' => false, 'error' => 'unauthorized')
    end
    [nil, 7, 'f' * 64, ''].each do |auth|
      socket = connect
      socket.gets
      socket.write(JSON.dump(nonce: 'c' * 32, auth: auth, body: body) + "\n")
      expect(JSON.parse(socket.read)).to eq('ok' => false, 'error' => 'unauthorized')
    end
    expect(handler).not_to have_received(:call)
  end

  it 'refuses a proof that is part of the right one, made for the other direction, or carries no real nonce' do
    handler = spy('request handler')
    allow(handler).to receive(:call).and_return(ok: true, payload: {})
    start_server(request_handler: handler, max_clients: 8)
    body = JSON.dump(command: 'snapshot', payload: {})
    send_with = lambda do |nonce = ('c' * 32), &auth|
      socket = connect
      challenge = JSON.parse(socket.gets)['challenge']
      socket.write(JSON.dump(nonce: nonce, auth: auth.call(challenge, nonce), body: body) + "\n")
      JSON.parse(socket.read)
    end
    refused = { 'ok' => false, 'error' => 'unauthorized' }

    right = ->(challenge, nonce) { handshake.mac('secret', 'request', challenge, nonce, body) }
    expect(send_with.call { |c, n| right.call(c, n)[0, 8] }).to eq(refused)
    expect(send_with.call { |c, n| right.call(c, n)[0, 63] }).to eq(refused)
    expect(send_with.call { |c, n| "#{right.call(c, n)}0" }).to eq(refused)
    expect(send_with.call { |c, n| handshake.mac('secret', 'response', c, n, body) }).to eq(refused)
    expect(send_with.call('not-a-nonce', &right)).to eq(refused)
    expect(send_with.call('C' * 31, &right)).to eq(refused)
    expect(handler).not_to have_received(:call)

    expect(send_with.call(&right)).to include('body')
    expect(handler).to have_received(:call).once
  end

  it 'takes no answer that is its own request handed back' do
    @listener = TCPServer.new('127.0.0.1', 0)
    @worker = Thread.new do
      socket = @listener.accept
      socket.write(JSON.dump(challenge: 'a' * 32) + "\n")
      sent = JSON.parse(socket.gets)
      socket.write(JSON.dump(auth: sent['auth'], body: sent['body']) + "\n")
    ensure
      socket&.close
    end
    client = client_class.new(host: '127.0.0.1', port: @listener.addr[1], auth_token: 'secret', timeout: 0.5, max_frame_bytes: 1024)
    expect(client.request('snapshot', ok: true)).to eq(ok: false, error: 'unverified response')
  end

  it 'refuses a request frame sent again on another connection' do
    handler = spy('request handler')
    allow(handler).to receive(:call).and_return(ok: true, payload: {})
    start_server(request_handler: handler)
    first = connect
    _, sent = prove(first, JSON.dump(command: 'snapshot', payload: {}))
    first.read

    again = connect
    again.gets
    again.write(sent)
    expect(JSON.parse(again.read)).to eq('ok' => false, 'error' => 'unauthorized')
    expect(handler).to have_received(:call).once
  end

  it 'never puts the token in a frame, from either end' do
    start_server(request_handler: ->(_request) { { ok: true, payload: {} } })
    socket = connect
    hello = socket.gets
    socket.write(JSON.dump(nonce: 'c' * 32, auth: handshake.mac('secret', 'request', JSON.parse(hello)['challenge'], 'c' * 32, '{}'), body: '{}') + "\n")
    expect(hello + socket.read).not_to include('secret')

    received = impostor("{\"ok\":true}\n")
    client = client_class.new(host: '127.0.0.1', port: @listener.addr[1], auth_token: 'secret', timeout: 0.3, max_frame_bytes: 1024)
    client.snapshot
    expect(received.pop).not_to include('secret')
  end

  it 'takes no success from an answer that does not prove the token' do
    forged = JSON.dump(auth: 'f' * 64, body: JSON.dump(ok: true, payload: {})) + "\n"
    ["{\"ok\":true}\n", forged].each do |response|
      impostor(response)
      client = client_class.new(host: '127.0.0.1', port: @listener.addr[1], auth_token: 'secret', timeout: 0.3, max_frame_bytes: 1024)
      expect(client.snapshot).to eq(ok: false, error: 'unverified response')
      expect(client.ping).to be(false)
      @worker.join(0.5)
      @listener.close
    end
  end

  it 'sends nothing to a listener that opens with no challenge' do
    ["{\"ok\":true}\n", "{\"challenge\":\"short\"}\n"].each do |opening|
      received = impostor('', challenge: nil)
      @worker.kill
      @worker = Thread.new do
        socket = @listener.accept
        socket.write(opening)
        received << socket.read
      ensure
        socket&.close
      end
      client = client_class.new(host: '127.0.0.1', port: @listener.addr[1], auth_token: 'secret', timeout: 0.3, max_frame_bytes: 1024)
      expect(client.snapshot).to eq(ok: false, error: 'no challenge')
      expect(received.pop).to eq('')
      @listener.close
    end
  end

  it 'expires partial frames without allowing slow arrivals to extend the deadline' do
    start_server
    socket = connect
    socket.gets
    socket.write('{')
    started = frame.now
    await { client_count == 1 }
    sleep 0.08
    socket.write('"')
    expect(IO.select([socket], nil, nil, 0.4)).not_to be_nil
    expect(socket.read).to eq('')
    expect(frame.now - started).to be < 1
  end

  it 'reserves the client slot before a handler thread is created and releases it on failure' do
    entered = Queue.new
    release = Queue.new
    calls = 0
    factory = lambda do |socket, &block|
      calls += 1
      if calls == 1
        entered << true
        release.pop
        raise 'factory failed'
      end
      Thread.new(socket, &block)
    end
    start_server(max_clients: 1, client_thread_factory: factory)
    first = connect
    await { !entered.empty? }
    expect(client_count).to eq(1)
    release << true
    expect(IO.select([first], nil, nil, 0.5)).not_to be_nil
    expect(first.read).to eq('')
    second = connect
    await { client_count == 1 && calls == 2 }
    second.close
    await { client_count.zero? }
  ensure
    release << true
  end

  it 'gives a new client the place of the one that has waited longest without a request' do
    start_server(max_clients: 2, timeout: 5)
    threads = Thread.list
    oldest = connect
    await { client_count == 1 }
    newer = connect
    await { client_count == 2 }

    client = client_class.new(host: '127.0.0.1', port: @server.port, auth_token: 'secret', timeout: 0.5)
    expect(client.ping).to be(true)

    expect(oldest.gets).to include('challenge')
    expect(IO.select([oldest], nil, nil, 0.5)).not_to be_nil
    expect(oldest.read).to eq('')
    # the other silent one keeps its place, and can still be answered
    prove(newer, JSON.dump(command: 'ping', payload: {}))
    expect(JSON.parse(JSON.parse(newer.gets)['body'])).to eq('ok' => true, 'payload' => { 'status' => 'ok' })
    await { client_count.zero? && (Thread.list - threads).empty? }
  end

  it 'never puts out a client whose request is being answered, and turns the new one away' do
    entered = Queue.new
    release = Queue.new
    handler = lambda do |_request|
      entered << true
      release.pop
      { ok: true, payload: { done: true } }
    end
    start_server(max_clients: 1, timeout: 5, request_handler: handler)
    answered = connect
    prove(answered, JSON.dump(command: 'hold', payload: {}))
    entered.pop

    turned_away = connect
    expect(IO.select([turned_away], nil, nil, 0.5)).not_to be_nil
    expect(turned_away.read).to eq('')
    release << true
    expect(JSON.parse(JSON.parse(answered.gets)['body'])).to eq('ok' => true, 'payload' => { 'done' => true })
  ensure
    release << true
  end

  it 'bounds a server write when the socket repeatedly makes no progress' do
    attempted = Queue.new
    release = Queue.new
    attempt_mutex = Mutex.new
    first_attempt = true
    factory = lambda do |socket, &block|
      # Exercise the real handler and socket while making write progress
      # deterministic instead of relying on host kernel buffer sizes.
      socket.define_singleton_method(:write_nonblock) do |_data, exception: false|
        raise 'unexpected raising write' if exception

        block_first = attempt_mutex.synchronize do
          next false unless first_attempt

          first_attempt = false
          true
        end
        if block_first
          attempted << true
          release.pop
        end
        :wait_writable
      end
      Thread.new(socket, &block)
    end
    start_server(client_thread_factory: factory,
                 request_handler: ->(_request) { { ok: true, payload: 'unread' } })
    # the first thing the server writes is its challenge
    connect
    await { !attempted.empty? }
    attempted.pop
    expect(client_count).to eq(1)
    started = frame.now
    release << true
    await { client_count.zero? }
    expect(frame.now - started).to be < 0.6
    expect(@server.instance_variable_get(:@client_threads)).to be_empty
  ensure
    release << true if release && release.empty?
  end

  it 'has no exchange that sends the token: a server and a client built without bounds prove it too' do
    plain = server_class.new(host: '127.0.0.1', port: 0, registry: nil, auth_token: 'secret')
    expect(plain.start).to be(true)
    @server = plain
    client = client_class.new(host: '127.0.0.1', port: plain.port, auth_token: 'secret')
    expect(client.ping).to be(true)

    old_style = connect
    expect(old_style.gets).to include('challenge')
    old_style.write(JSON.dump(command: 'ping', auth: 'secret', payload: {}) + "\n")
    expect(JSON.parse(old_style.gets)).to eq('ok' => false, 'error' => 'unauthorized')

    received = impostor(JSON.dump(ok: true, payload: {}) + "\n", challenge: nil)
    expect(client_class.new(host: '127.0.0.1', port: @listener.addr[1], auth_token: 'secret').ping).to be(false)
    expect(received.pop).to eq('')
  end

  it 'closes reserved sockets during shutdown even before thread creation returns' do
    entered = Queue.new
    release = Queue.new
    factory = lambda do |socket, &block|
      entered << true
      release.pop
      Thread.new(socket, &block)
    end
    start_server(client_thread_factory: factory)
    socket = connect
    await { !entered.empty? }
    started = frame.now
    @server.stop
    expect(frame.now - started).to be < 0.5
    expect(IO.select([socket], nil, nil, 0.5)).not_to be_nil
    expect(socket.read).to eq('')
    expect(client_count).to eq(0)
  ensure
    release << true
  end

  it 'caps client responses and rejects incomplete frames' do
    ["x" * 1025, '{"ok":false}'].each do |response|
      impostor(response)
      client = client_class.new(host: '127.0.0.1', port: @listener.addr[1], auth_token: 'secret', timeout: 0.3, max_frame_bytes: 1024)
      expect(client.snapshot).to eq(ok: false, error: response.size > 1024 ? 'frame too large' : 'incomplete frame')
      @worker.join(0.5)
      @listener.close
    end
  end

  it 'bounds client writes when the peer never reads the request' do
    @listener = TCPServer.new('127.0.0.1', 0)
    accepted = Queue.new
    @worker = Thread.new { accepted << @listener.accept }
    factory = lambda do |host, port, deadline:|
      expect(deadline).to be > frame.now
      socket = TCPSocket.new(host, port)
      socket.setsockopt(Socket::SOL_SOCKET, Socket::SO_SNDBUF, 1024)
      socket
    end
    client = client_class.new(host: '127.0.0.1', port: @listener.addr[1], auth_token: 'secret',
                              socket_factory: factory, timeout: 0.1, max_frame_bytes: 8_000_000)
    started = frame.now
    expect(client.request('snapshot', data: 'x' * 4_000_000)).to eq(ok: false, error: 'transport timeout')
    expect(frame.now - started).to be < 0.5
    await { !accepted.empty? }
    (@sockets ||= []) << accepted.pop
  end

  it 'uses the same client deadline for connect, write, and response waits' do
    socket = instance_double(Socket, close: nil)
    observed = []
    factory = lambda do |_host, _port, deadline:|
      observed << deadline
      socket
    end
    allow(frame).to receive(:write) { |_socket, _request, deadline:, **_options| observed << deadline }
    frames = [JSON.dump(challenge: 'a' * 32) + "\n", "{\"ok\":false,\"error\":\"refused\"}\n"]
    allow(frame).to receive(:read) do |_socket, deadline:, **_options|
      observed << deadline
      frames.shift
    end
    client = client_class.new(host: '127.0.0.1', port: 1, auth_token: 'secret', timeout: 0.2, socket_factory: factory)
    expect(client.snapshot).to eq(ok: false, error: 'refused')
    expect(observed.size).to eq(4)
    expect(observed.uniq.size).to eq(1)
    expect(socket).to have_received(:close)
  end

  it 'closes a socket when the nonblocking connection exceeds its deadline' do
    socket = instance_double(Socket, connect_nonblock: :wait_writable, close: nil)
    allow(Socket).to receive(:new).and_return(socket)
    allow(IO).to receive(:select).with(nil, [socket], nil, kind_of(Numeric)).and_return(nil)
    expect(socket).not_to receive(:write_nonblock)
    client = client_class.new(host: '127.0.0.1', port: 1, auth_token: 'secret', timeout: 0.2)

    expect(client.snapshot).to eq(ok: false, error: 'transport timeout')
    expect(socket).to have_received(:close)
  end

  it 'rejects a failed nonblocking connection before attempting a request' do
    socket = instance_double(Socket, connect_nonblock: :wait_writable, close: nil)
    allow(Socket).to receive(:new).and_return(socket)
    allow(IO).to receive(:select).and_return([socket])
    allow(socket).to receive(:getsockopt)
      .with(Socket::SOL_SOCKET, Socket::SO_ERROR)
      .and_return(instance_double(Socket::Option, int: Errno::ECONNREFUSED::Errno))
    expect(socket).not_to receive(:write_nonblock)
    client = client_class.new(host: '127.0.0.1', port: 1, auth_token: 'secret', timeout: 0.2)

    expect(client.snapshot).to include(ok: false, error: a_string_matching(/refused/i))
    expect(socket).to have_received(:close)
  end

  it 'refuses oversized outgoing requests without opening a connection' do
    factory = spy('socket factory')
    client = client_class.new(host: '127.0.0.1', port: 1, auth_token: 'secret',
                              timeout: 0.2, max_frame_bytes: 64, socket_factory: factory)
    expect(client.request('snapshot', data: 'x' * 65)).to eq(ok: false, error: 'frame too large')
    expect(factory).not_to have_received(:call)
  end

  it 'rejects invalid bounds before opening sockets' do
    [0, -1, Float::INFINITY, Float::NAN, '1', false].each do |timeout|
      expect { client_class.new(host: '127.0.0.1', port: 1, auth_token: 'secret', timeout: timeout) }.to raise_error(ArgumentError)
    end
    [0, -1, 0.5, false].each do |max_bytes|
      expect { client_class.new(host: '127.0.0.1', port: 1, auth_token: 'secret', max_frame_bytes: max_bytes) }.to raise_error(ArgumentError)
    end
    expect { server_class.new(host: '127.0.0.1', port: 0, registry: nil, auth_token: 'secret', max_clients: 0) }.to raise_error(ArgumentError)
  end
end
