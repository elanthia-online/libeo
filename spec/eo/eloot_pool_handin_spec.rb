# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../lic_source'
require_relative '../../scripts/eo/town/locksmith'

# eloot.lic cannot be loaded outside Lich, so Sell.locksmith_pool is read
# from the file and run against hands that hold what was last dragged into
# them and a worker who takes what the example says. What is watched is the
# right hand at each GIVE: a box given from an empty hand is six seconds lost
# and a box not handed in.
RSpec.describe 'eloot Sell.locksmith_pool' do
  let(:box) { Struct.new(:id, :name, :type) }
  let(:boxes) { %w[1 2 3].map { |id| box.new(id, "box #{id}", 'box') } }
  let(:empty) { box.new(nil, 'Empty', nil) }
  let(:hands) { { right: empty, left: empty } }
  let(:did) { [] }
  let(:given) { [] }

  # @param answers [Hash{String => Symbol}] what the worker does with a box, by id; :deposited when not named
  def hand_in(answers = {})
    held = hands
    log = did
    gave = given
    nothing = empty
    silver = { 'Locksmith Pool' => 0, 'Pool Dropoff' => 0 }
    settings = { use_standard_tipping: true, sell_locksmith_pool_tip: 300 }
    stub_const('GameObj', Module.new do
      define_singleton_method(:right_hand) { held[:right] }
      define_singleton_method(:left_hand) { held[:left] }
    end)
    stub_const('ELoot', Module.new do
      define_singleton_method(:f2p?) { false }
      define_singleton_method(:data) { Struct.new(:settings, :silver_breakdown).new(settings, silver) }
      define_singleton_method(:msg) { |text:, **| log << [:said, text.strip] }
      define_singleton_method(:reset_disk_full) { nil }
      define_singleton_method(:go2) { |_place| nil }
      define_singleton_method(:find_worker) { Struct.new(:id).new('9') }
      define_singleton_method(:wait_for_disk) { nil }
      define_singleton_method(:find_boxes) { [] }
      define_singleton_method(:box_unphase) { |thing| thing }
    end)
    stub_const('Inventory', Module.new do
      define_singleton_method(:free_hands) { |**| held[:right] = held[:left] = nothing }
      define_singleton_method(:drag) { |thing| held[:right] = thing }
      define_singleton_method(:single_drag) do |thing, *|
        log << [:put_away, thing.id]
        %i[right left].each { |side| held[side] = nothing if held[side].id == thing.id }
      end
    end)
    allow(EO).to receive(:settle)
    allow(EO::Locksmith::Pool).to receive(:give) do |_worker, _tip|
      in_hand = held[:right]
      gave << in_hand.id
      outcome = in_hand.id.nil? ? :none : answers.fetch(in_hand.id, :deposited)
      held[:right] = nothing if outcome == :deposited
      EO::Locksmith::Pool::Given.new(outcome: outcome, silver: outcome == :deposited ? 2_686 : nil)
    end
    sell = LicSource.module_with('eloot.lic', :locksmith_pool, :pool_box_order, within: 'Sell')
    sell.define_singleton_method(:fput) do |command|
      log << command
      held[:right], held[:left] = held[:left], held[:right] if command == 'swap'
    end
    stub_const('Sell', sell)
    sell.locksmith_pool(boxes)
    silver
  end

  it 'hands in every box, each from the right hand, and counts each' do
    silver = hand_in
    expect(given).to eq(%w[1 2 3])
    expect(silver).to eq('Locksmith Pool' => -8_058, 'Pool Dropoff' => 3)
    expect(did).to be_empty
  end

  it 'puts a box refused for want of silver away, says so, and gives the next from the right hand' do
    silver = hand_in('1' => :short)
    expect(given).to eq(%w[1 2 3])
    expect(did).to eq([[:said, 'Not enough silver for the locksmith to take box 1; keeping it.'], [:put_away, '1']])
    expect(silver).to eq('Locksmith Pool' => -5_372, 'Pool Dropoff' => 2)
  end

  it 'does the same for each box refused, and counts none of them' do
    silver = hand_in('1' => :short, '2' => :short, '3' => :short)
    expect(given).to eq(%w[1 2 3])
    expect(did.count { |entry| entry.first == :put_away }).to eq(3)
    expect(did).not_to include('swap')
    expect(silver).to eq('Locksmith Pool' => 0, 'Pool Dropoff' => 0)
  end
end
