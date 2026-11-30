# frozen_string_literal: true

require_relative '../spec_helper'
require_relative '../lic_source'

# eloot's setup window: what its controls report, and what Keep Scrolls refuses.
RSpec.describe 'eloot setup' do
  let(:setup) do
    mod = LicSource.module_with('eloot.lic', :control, :accept_entry?)
    mod.const_set(:LISTS, %i[loot_keep sell_keep_scrolls].freeze)
    mod.const_set(:Spell, Module.new { define_singleton_method(:[]) { |n| n.to_i == 9999 ? nil : n.to_i } })
    base = Class.new do
      attr_reader :status

      def control(_ui, key, **props) = [key, props]
    end
    Class.new(base) { include mod }.new
  end

  describe '#control' do
    it 'gives a control without events a change handler, so an edit greyed out later is still saved' do
      _key, props = setup.control(nil, :skin_kneel, label: 'Kneel')
      expect(props[:on]).to include(:change)
    end

    it 'keeps the events a control already has' do
      handler = { change: ->(_ev) { :gate } }
      expect(setup.control(nil, :skin_enable, on: handler).last[:on]).to be(handler)
    end

    it 'leaves list tables and their entry, Add and Delete to the form' do
      %i[loot_keep loot_keep_entry loot_keep_add loot_keep_delete].each do |key|
        expect(setup.control(nil, key).last).not_to have_key(:on)
      end
    end
  end

  describe '#accept_entry?' do
    it 'refuses a scroll without a spell number, and says so' do
      expect(setup.accept_entry?(:sell_keep_scrolls, 'nope')).to be(false)
      expect(setup.status).to include('does not start with a spell number')
    end

    it 'refuses a number that is not a spell, and says that instead' do
      expect(setup.accept_entry?(:sell_keep_scrolls, '9999')).to be(false)
      expect(setup.status).to eq('9999 is not a known spell number.')
    end

    it 'takes a known spell, and other lists as they are' do
      expect(setup.accept_entry?(:sell_keep_scrolls, '101 vibrant')).to be(true)
      expect(setup.accept_entry?(:loot_keep, 'anything')).to be(true)
    end
  end
end
