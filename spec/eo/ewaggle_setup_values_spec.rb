# frozen_string_literal: true

require_relative '../spec_helper'
require_relative '../lic_source'

# ewaggle's setup window keeps values set from the command line on Save:
# a sonic armor in any case, and numbers outside the window's range.
RSpec.describe 'ewaggle setup values' do
  def setup_with(settings)
    mod = LicSource.module_with('ewaggle.lic', :spin_value, :armor_value, :normalize, within: 'Ewaggle')
    klass = Class.new do
      include mod

      def initialize(settings) = @settings = settings
    end
    mod.const_set(:CHECKS, { use_mana: true })
    mod.const_set(:SPINS, { stop_mana: [0, 100] })
    mod.const_set(:SONIC_ARMOR, ['Leather', 'Chain Mail'])
    klass.new(settings)
  end

  let(:base) { { cast_list: [], not_to_cast: [], stop_mana: 250, sonic_armor: '' } }

  it 'shows a sonic armor typed in another case in the list spelling' do
    expect(setup_with(base.merge(sonic_armor: 'chain mail')).armor_value).to eq('Chain Mail')
  end

  it 'keeps a sonic armor that is not on the list' do
    expect(setup_with(base.merge(sonic_armor: 'Robes')).armor_value).to eq('Robes')
  end

  it 'keeps an out-of-range number left as displayed' do
    setup = setup_with(base)
    draft = { stop_mana: setup.spin_value(:stop_mana) }
    expect(setup.normalize(draft)[:stop_mana]).to eq(250)
  end

  it 'takes a number the player changed' do
    expect(setup_with(base).normalize({ stop_mana: 40 })[:stop_mana]).to eq(40)
  end
end
