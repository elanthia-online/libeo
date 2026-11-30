# frozen_string_literal: true

require_relative '../spec_helper'
require_relative '../lic_source'

# ecleanse.lic cannot be loaded outside Lich, so Ecleanse.conditions is read
# from the file and run against stand-ins for what it asks about.
RSpec.describe 'ecleanse Ecleanse.conditions' do
  # wrong: the conditions that are true, as :stunned, :webbed, :bound,
  # :poisoned, :diseased, :grounded, :magical
  def queued(*wrong)
    afflictions = Module.new
    afflictions.define_singleton_method(:poisoned?) { wrong.include?(:poisoned) }
    afflictions.define_singleton_method(:grounded?) { wrong.include?(:grounded) }
    afflictions.define_singleton_method(:magical?) { wrong.include?(:magical) }
    stub_const('EO', Module.new)
    stub_const('EO::Cleanse', Module.new { def self.sigil_wounds? = false })
    stub_const('EO::Cleanse::Afflictions', afflictions)
    data = Struct.new(:cloud, :globe, :runestone, :web, :settings).new(nil, nil, nil, nil, { determination: false })
    stub_const('Ecleanse', Struct.new(:data).new(data))

    script = LicSource.module_with('ecleanse.lic', :conditions)
    script.define_singleton_method(:checkstunned) { wrong.include?(:stunned) }
    script.define_singleton_method(:checkwebbed) { wrong.include?(:webbed) }
    script.define_singleton_method(:checkbound) { wrong.include?(:bound) }
    script.define_singleton_method(:checkdisease) { wrong.include?(:diseased) }
    script.conditions.select(&:first).map(&:last)
  end

  it 'queues nothing when nothing is wrong' do
    expect(queued).to be_empty
  end

  it 'sees to the stun before the poison' do
    expect(queued(:poisoned, :stunned)).to eq(%i[remove_stun remove_poison])
  end

  it 'sees to the stun before the disease' do
    expect(queued(:diseased, :stunned)).to eq(%i[remove_stun remove_disease])
  end

  it 'sees to a web or a bind before the poison and the disease' do
    expect(queued(:poisoned, :diseased, :webbed)).to eq(%i[remove_web_bound remove_poison remove_disease])
    expect(queued(:poisoned, :bound)).to eq(%i[remove_web_bound remove_poison])
  end

  it 'queues every condition that is true, the stun first' do
    expect(queued(:magical, :grounded, :diseased, :poisoned, :webbed, :stunned))
      .to eq(%i[remove_stun remove_web_bound remove_poison remove_disease remove_grounded remove_magical])
  end
end
