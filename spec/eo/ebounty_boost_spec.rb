# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../lic_source'

# ebounty.lic cannot be loaded outside Lich, so Task.wait_for_bounty is read
# from the file: what ebounty does while the Next Bounty cooldown runs, and
# when it spends a Bounty Boost on it.
RSpec.describe 'ebounty Task.wait_for_bounty' do
  let(:did) { [] }

  def wait_for_bounty(use_boosts:, held:, running:, basic: false)
    log = did
    settings = { use_boosts: use_boosts, basic: basic }
    stub_const('EBounty', Module.new do
      define_singleton_method(:data) { Struct.new(:settings).new(settings) }
      define_singleton_method(:msg) { |*| nil }
      define_singleton_method(:exit_script) { log << :exit }
      define_singleton_method(:load_default_profile) { log << :default_profile }
    end)
    stub_const('Hunting', Module.new { define_singleton_method(:go_hunting) { log << :hunt } })
    stub_const('Effects::Buffs', Module.new { define_singleton_method(:active?) { |name| running && name == 'Bounty Boost' } })
    stub_const('EO::Guild::Taskmaster', Module.new do
      define_singleton_method(:boosts) { (log << :counted) && held }
      define_singleton_method(:boost!) { log << :boosted }
    end)
    task = LicSource.module_with('ebounty.lic', :wait_for_bounty, within: 'Task')
    task.define_singleton_method(:sleep) { |seconds| log << [:sleep, seconds] }
    task.wait_for_bounty
    did - [:counted]
  end

  it 'spends a boost when the setting is on, one is held and none is running' do
    expect(wait_for_bounty(use_boosts: true, held: 2, running: false)).to eq([:boosted])
  end

  it 'spends none with the setting off, and does not ask the game how many are held' do
    expect(wait_for_bounty(use_boosts: false, held: 2, running: false)).to eq(%i[default_profile hunt])
    expect(did).not_to include(:counted)
  end

  it 'spends none when none is held' do
    expect(wait_for_bounty(use_boosts: true, held: 0, running: false)).to eq(%i[default_profile hunt])
  end

  it 'spends none while one is running, and waits for its next task' do
    expect(wait_for_bounty(use_boosts: true, held: 2, running: true)).to eq([[:sleep, 4]])
    expect(wait_for_bounty(use_boosts: false, held: 2, running: true).last).to eq([:sleep, 4])
  end

  it 'stops, in basic mode, when there is no boost to wait on' do
    expect(wait_for_bounty(use_boosts: false, held: 0, running: false, basic: true)).to eq([:exit])
  end
end

# Task.bounty_remove hands the task back; whether a voucher may follow is the
# caller's word, passed on to the library with ebounty's policy.
RSpec.describe 'ebounty Task.bounty_remove' do
  let(:asked) { [] }
  let(:task) { LicSource.module_with('ebounty.lic', :bounty_remove, within: 'Task') }

  before do
    log = asked
    stub_const('EBounty', Module.new do
      define_singleton_method(:msg) { |*| nil }
      define_singleton_method(:policy) { :the_policy }
      define_singleton_method(:guild_stop) { |error| log << [:stopped, error.message] }
    end)
    stub_const('EO::Guild::Error', Class.new(StandardError))
    stub_const('EO::Guild::Taskmaster', Module.new { define_singleton_method(:remove) { |policy, voucher:| log << [policy, voucher] } })
  end

  it 'lets a voucher follow unless told only to remove' do
    task.bounty_remove
    task.bounty_remove(true)
    expect(asked).to eq([[:the_policy, true], [:the_policy, false]])
  end

  it 'stops with the reason where the taskmaster dialogue gave up' do
    allow(EO::Guild::Taskmaster).to receive(:remove).and_raise(EO::Guild::Error, 'no taskmaster here')
    task.bounty_remove
    expect(asked).to eq([[:stopped, 'no taskmaster here']])
  end
end
