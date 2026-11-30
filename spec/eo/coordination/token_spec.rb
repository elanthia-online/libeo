# frozen_string_literal: true

require_relative '../../spec_helper'
require_relative '../../../scripts/eo/coordination/protocol'

RSpec.describe 'A coordination token' do
  let(:token) { 'f3a9c1d27b6e4805a1c93e7d5b20f864' }
  let(:identity) do
    { game: 'GS3', character: 'Skooshii', incarnation: 'session-one', connection_generation: 0, run_id: 'hunter-one' }
  end
  let(:peer) { identity.merge(character: 'Calvix', incarnation: 'session-two', run_id: 'lab-one') }
  let(:session) { EO::Coordination::Session.new(game: 'GS3', character: 'Skooshii', run_id: 'hunter-one', read_token: token, enabled: true) }
  let(:grant) do
    EO::Coordination::Operations::Grant.new(session: session, peer: peer, control_token: token,
                                            operations: { 'hold' => { required: [], optional: [] } }, enabled: true)
  end

  after do
    grant.close
    session.close
  end

  it 'is not in what an endpoint or a client prints as, started or not' do
    session.start
    grant.start
    transport = EO::Coordination::Transport::Client.new(host: '127.0.0.1', port: 1, auth_token: token, max_frame_bytes: 1024, timeout: 0.1)
    server = EO::Coordination::Transport::Server.new(host: '127.0.0.1', port: 0, registry: nil, auth_token: token, max_clients: 1)
    reader = EO::Coordination::Client.new(descriptor: session.descriptor, read_token: token)
    requester = EO::Coordination::Operations::Client.new(descriptor: grant.descriptor, control_token: token, local_identity: peer)

    printed = [session, grant, transport, server, reader, requester].to_h { |object| [object.class.name, object.inspect] }
    expect(printed.size).to eq(6)
    expect(printed.select { |_, text| text.include?(token) }.keys).to be_empty
    expect(printed['EO::Coordination::Session']).to include('Skooshii')
    expect(printed['EO::Coordination::Operations::Grant']).to include('Skooshii', 'Calvix')
    expect(printed['EO::Coordination::Transport::Server']).to include('127.0.0.1')
  end

  it 'is not read back from a server' do
    server = EO::Coordination::Transport::Server.new(host: '127.0.0.1', port: 0, registry: nil, auth_token: token)
    expect(server).not_to respond_to(:auth_token)
  end
end
