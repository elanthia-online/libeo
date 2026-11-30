# frozen_string_literal: true

require 'json'
require 'socket'
require 'ipaddr'

require_relative 'bounded_frame'

module EO
  module Coordination
    # Bounded JSON-over-loopback implementation shared by protocol endpoints.
    module Transport
      # Thin JSON client for the local active sessions service.
      #
      # The client intentionally knows nothing about lifecycle semantics. It is
      # only responsible for packaging JSON commands, reading JSON responses,
      # and normalizing failures into a predictable `{ ok: false, error: ... }`
      # shape for higher-level callers.
      class Client
        # Maximum number of seconds to wait for a server response before
        # treating the request as failed.
        #
        # @return [Numeric]
        READ_TIMEOUT = 1

        # @param host [String]
        # @param port [Integer]
        # @param auth_token [String]
        # @param socket_factory [#call] builds a connected client socket; in
        #   bounded mode must honor the supplied absolute monotonic deadline:
        #   keyword and close any socket it cannot return
        # @param max_frame_bytes [Integer, nil] optional request/response byte cap
        # @param timeout [Numeric, nil] total connect/write/read deadline seconds
        # @return [void]
        def initialize(host:, port:, auth_token:, socket_factory: nil, max_frame_bytes: nil, timeout: nil)
          @host = host
          @port = port
          @auth_token = auth_token
          @bounded = !max_frame_bytes.nil? || !timeout.nil?
          @max_frame_bytes = max_frame_bytes.nil? ? BoundedFrame::DEFAULT_MAX_BYTES : max_frame_bytes
          @timeout = timeout.nil? ? READ_TIMEOUT : timeout
          BoundedFrame.validate!(@timeout, @max_frame_bytes) if @bounded
          @socket_factory = socket_factory || (@bounded ? method(:connect_bounded) : ->(connect_host, connect_port) { TCPSocket.new(connect_host, connect_port) })
        end

        # The token is left out: what an object prints as ends up in logs
        # and in error messages.
        #
        # @return [String]
        def inspect
          "#<#{self.class.name} #{@host}:#{@port}>"
        end

        # Sends a raw command payload to the active sessions service.
        #
        # @param command [String] protocol command name
        # @param payload [Hash] request-specific payload
        # @return [Hash] parsed response payload or a normalized error hash
        def request(command, payload = {})
          return bounded_request(command, payload) if @bounded

          socket = @socket_factory.call(@host, @port)
          socket.write(JSON.dump(command: command, auth: @auth_token, payload: payload) + "\n")
          raw = read_response(socket)
          return { ok: false, error: 'read timeout' } unless raw

          response = JSON.parse(raw.to_s, symbolize_names: true)
          return { ok: false, error: 'invalid response type' } unless response.is_a?(Hash)

          response
        rescue StandardError => e
          { ok: false, error: e.message }
        ensure
          socket&.close rescue nil
        end

        # Sends a lightweight health probe to the service.
        #
        # @return [Boolean] true when the service responds with `ok: true`
        def ping
          request('ping').fetch(:ok, false)
        end

        # Registers or updates a session over the transport.
        #
        # @param payload [Hash]
        # @return [Hash]
        def upsert(payload)
          request('upsert', payload)
        end

        # Removes a session by pid over the transport.
        #
        # @param pid [Integer]
        # @return [Hash]
        def remove(pid)
          request('remove', pid: pid)
        end

        # Requests the current active sessions snapshot.
        #
        # @return [Hash]
        def snapshot
          request('snapshot')
        end

        private

        # Connects only to a numeric address, avoiding unbounded DNS resolution.
        # Coordination supplies a loopback address; legacy hostname support is
        # unchanged when bounds are absent.
        # @param host [String] numeric IP address
        # @param port [Integer] TCP port
        # @param deadline [Numeric] absolute local monotonic deadline
        # @return [Socket] connected socket
        def connect_bounded(host, port, deadline:)
          address = Addrinfo.tcp(IPAddr.new(host).to_s, port)
          socket = Socket.new(address.afamily, Socket::SOCK_STREAM, 0)
          result = socket.connect_nonblock(address, exception: false)
          if result == :wait_writable
            raise IOError, 'transport timeout' unless IO.select(nil, [socket], nil, BoundedFrame.remaining(deadline))

            error = socket.getsockopt(Socket::SOL_SOCKET, Socket::SO_ERROR).int
            raise SystemCallError.new('connect', error) unless error.zero?
          end
          BoundedFrame.remaining(deadline)
          socket
        rescue StandardError
          socket&.close rescue nil
          raise
        end

        # Sends one request with a deadline shared by connection, the server's
        # challenge, the write and the read. The token is proved, not sent, and
        # a success is taken only from an answer that proves it in turn.
        # @param command [String] protocol command
        # @param payload [Hash] request data
        # @return [Hash] protocol response or normalized error
        def bounded_request(command, payload)
          deadline = BoundedFrame.now + @timeout
          body = JSON.dump(command: command, payload: payload)
          nonce = Handshake.nonce
          # the frame's size does not depend on the MAC's value: checked before connecting
          raise IOError, 'frame too large' if request_frame(nonce, '0' * 64, body).bytesize > @max_frame_bytes

          socket = @socket_factory.call(@host, @port, deadline: deadline)
          challenge = read_frame(socket, deadline)[:challenge]
          raise IOError, 'no challenge' unless Handshake.nonce?(challenge)

          auth = Handshake.mac(@auth_token, 'request', challenge, nonce, body)
          BoundedFrame.write(socket, request_frame(nonce, auth, body), deadline: deadline, max_bytes: @max_frame_bytes)
          open_answer(read_frame(socket, deadline), challenge, nonce)
        rescue StandardError => e
          { ok: false, error: e.message }
        ensure
          socket&.close rescue nil
        end

        def request_frame(nonce, auth, body) = JSON.dump(nonce: nonce, auth: auth, body: body) + "\n"

        # @return [Hash] one frame, parsed
        # @raise [IOError] when it is not a JSON object
        def read_frame(socket, deadline)
          frame = JSON.parse(BoundedFrame.read(socket, deadline: deadline, max_bytes: @max_frame_bytes), symbolize_names: true, max_nesting: 16)
          raise IOError, 'invalid response type' unless frame.is_a?(Hash)

          frame
        end

        # The response inside the server's answer. A sealed answer must carry
        # the MAC only the token's holder can make; a bare one is taken only as
        # the refusal it is, never as a success.
        #
        # @return [Hash]
        def open_answer(envelope, challenge, nonce)
          sealed = envelope[:body]
          unless envelope.key?(:body)
            return envelope[:ok] == false ? envelope : { ok: false, error: 'unverified response' }
          end
          unless sealed.is_a?(String) && Handshake.same?(envelope[:auth], Handshake.mac(@auth_token, 'response', challenge, nonce, sealed))
            return { ok: false, error: 'unverified response' }
          end

          response = JSON.parse(sealed, symbolize_names: true, max_nesting: 16)
          response.is_a?(Hash) ? response : { ok: false, error: 'invalid response type' }
        end

        # Reads a single newline-terminated JSON response without allowing
        # partial frames to block indefinitely.
        #
        # @param socket [IO]
        # @return [String, nil]
        def read_response(socket)
          deadline = BoundedFrame.now + READ_TIMEOUT
          buffer = +''

          loop do
            remaining = deadline - BoundedFrame.now
            return nil if remaining <= 0
            return nil unless IO.select([socket], nil, nil, remaining)

            chunk = socket.read_nonblock(1024, exception: false)
            case chunk
            when :wait_readable
              next
            when nil
              break
            else
              buffer << chunk
              break if buffer.include?("\n")
            end
          end

          buffer.empty? ? nil : buffer
        rescue IO::WaitReadable
          nil
        end
      end
    end
  end
end
