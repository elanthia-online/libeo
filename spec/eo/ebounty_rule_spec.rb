# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../lic_source'
require_relative '../../scripts/eo/guild/tables'
require_relative '../../scripts/eo/guild/completion'

# ebounty.lic cannot be loaded outside Lich, so Hunting.set_eval is read from
# the file and run with libeo's real completion rule: what the rule bigshot
# checks each tick says for a finished task, by the two settings that decide
# when the hunt stops.
RSpec.describe 'ebounty Hunting.set_eval' do
  let(:done) { 'You have succeeded in your task and can return to the Adventurer\'s Guild to receive your reward.' }
  let(:op) { {} }

  def rule(keep_hunting:, exp_pause:)
    settings = { keep_hunting: keep_hunting, exp_pause: exp_pause, extra_skin: 0 }
    data = Struct.new(:settings, :bounty_rule).new(settings, nil)
    stub_const('EBounty', Module.new do
      define_singleton_method(:data) { data }
      define_singleton_method(:msg) { |*| nil }
    end)
    vars = op
    stub_const('UserVars', Module.new { define_singleton_method(:op) { vars } })
    stub_const('Bounty', Module.new { define_singleton_method(:task) { Struct.new(:type, :requirements).new(:cull, {}) } })
    text = done
    hunting = LicSource.module_with('ebounty.lic', :set_eval, within: 'Hunting')
    hunting.define_singleton_method(:checkbounty) { text }
    hunting.define_singleton_method(:sleep) { |_seconds| nil }
    hunting.set_eval
    data.bounty_rule
  end

  def complete?(rule, mind:)
    rule.complete?(bounty_text: done, mind_percent: mind, saturated: mind > 100) ? true : false
  end

  it 'stops for the turn-in when the task is done and the mind is full, with neither setting on' do
    plain = rule(keep_hunting: false, exp_pause: false)
    expect(complete?(plain, mind: 50)).to be(false)
    expect(complete?(plain, mind: 100)).to be(true)
    expect(complete?(plain, mind: 105)).to be(true)
  end

  it 'keeps hunting a finished task while the mind is saturated, with Keep Hunting on' do
    keep = rule(keep_hunting: true, exp_pause: false)
    expect(complete?(keep, mind: 100)).to be(true)
    expect(complete?(keep, mind: 105)).to be(false)
  end

  it 'stops once the mind is over full, with Keep Hunting and Pause for Experience both on' do
    both = rule(keep_hunting: true, exp_pause: true)
    expect(complete?(both, mind: 100)).to be(false)
    expect(complete?(both, mind: 105)).to be(true)
  end
end
