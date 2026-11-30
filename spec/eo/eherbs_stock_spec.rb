# frozen_string_literal: true

require_relative '../spec_helper'
require_relative '../lic_source'

# eherbs' stocking: where it plans to shop, whether a herbalist can be
# reached, and whether a kit is read as one on every run.
RSpec.describe 'eherbs stocking' do
  # Rooms by id: [location, nearest herbalist id, nearest town id]
  def map_from(here:, rooms:)
    room_class = Struct.new(:id, :location, :herbalist, :town) do
      def find_nearest_by_tag(tag) = tag == 'herbalist' ? herbalist : town
    end
    built = rooms.transform_values { |v| room_class.new(nil, *v) }
    built.each { |id, r| r.id = id }
    Module.new do
      define_singleton_method(:current) { built[here] }
      define_singleton_method(:[]) { |id| built[id] }
    end
  end

  describe 'Actions.shop_location' do
    let(:stocked) { ['the Isle of Four Winds', "Kraken's Fall"] }

    def location_from(here, rooms)
      mod = LicSource.module_with('eherbs.lic', :shop_location, within: 'Actions')
      mod.const_set(:Room, map_from(here: here, rooms: rooms))
      sells = stocked
      mod.const_set(:EHerbs, Module.new { define_singleton_method(:location_stocked?) { |place| sells.include?(place) } })
      mod.shop_location
    end

    it 'shops here when here sells herbs' do
      expect(location_from(1, 1 => ["Kraken's Fall", 2, 1], 2 => ['the Isle of Four Winds', nil, nil])).to eq("Kraken's Fall")
    end

    it "plans a Mist Harbor room by the herbalist's location, the one the table lists" do
      rooms = { 3668 => ['Mist Harbor', 16_349, 3668], 16_349 => ['the Isle of Four Winds', 16_349, 3668] }
      expect(location_from(3668, rooms)).to eq('the Isle of Four Winds')
    end

    it 'falls back to the nearest town when the herbalist location is not in the table' do
      rooms = { 1 => ['a ship', 2, 3], 2 => ['nowhere known', nil, nil], 3 => ["Kraken's Fall", nil, nil] }
      expect(location_from(1, rooms)).to eq("Kraken's Fall")
    end

    it 'answers here when nothing reachable sells herbs, and does not raise without a herbalist' do
      expect(location_from(1, 1 => ['a ship', nil, nil])).to eq('a ship')
    end
  end

  describe 'Utility.herbalist_reachable?' do
    def reachable?(current)
      mod = LicSource.module_with('eherbs.lic', :herbalist_reachable?, within: 'Utility')
      mod.const_set(:Room, Module.new { define_singleton_method(:current) { current } })
      mod.herbalist_reachable?
    end

    let(:room) { Struct.new(:id, :herbalist) { def find_nearest_by_tag(_tag) = herbalist } }

    it 'is true when the map has a path to a herbalist (FWI included when the map times it)' do
      expect(reachable?(room.new(1, 16_349))).to be(true)
    end

    it 'is false when the map finds none, as on a ship with no route to FWI' do
      expect(reachable?(room.new(1, nil))).to be(false)
    end

    it 'is false in an unknown room' do
      expect(reachable?(nil)).to be(false)
      expect(reachable?(room.new(nil, 5))).to be(false)
    end
  end

  describe 'Actions.stock_herbs with a Survivalist\'s Kit' do
    let(:calls) { [] }

    # A sack the run has not read yet: survival_kit is nil until analyze!.
    def sack_double(kit:)
      log = calls
      sack = Struct.new(:survival_kit, :close_after) do
        define_method(:carried?) { true }
        define_method(:open) { :open }
      end.new(nil, false)
      sack.define_singleton_method(:analyze!) { log << :analyze; self.survival_kit = kit }
      sack
    end

    def stock(sack, arg = 'herbs')
      log = calls
      mod = LicSource.module_with('eherbs.lic', :stock_herbs, within: 'Actions')
      mod.define_singleton_method(:sack) { sack }
      mod.define_singleton_method(:stock_action) { |_list, form = nil| log << [:stock_action, form] }
      mod.define_singleton_method(:deposit) { nil }
      mod.define_singleton_method(:_respond) { |*| nil }
      mod.define_singleton_method(:exit) { raise SystemExit }
      mod.const_set(:Actions, mod)
      utility = Module.new
      %i[assert_herbsack_var assert_herbalist_reachable warn_unset_stock_percent go2 store_herb].each do |m|
        utility.define_singleton_method(m) { |*| nil }
      end
      mod.const_set(:Utility, utility)
      mod.const_set(:Msg, Module.new { define_singleton_method(:monsterbold) { |t| t } })
      vars = ['stock', 'stock', arg]
      mod.const_set(:Script, Module.new { define_singleton_method(:current) { Struct.new(:vars).new(vars) } })
      mod.const_set(:Room, Module.new { define_singleton_method(:current) { Struct.new(:location).new('the Isle of Four Winds') } })
      start = Struct.new(:id).new(1)
      mod.const_set(:EHerbs, Module.new { define_singleton_method(:data) { { split_blood: false, start_room: start } } })
      herbs = Module.new
      herbs.const_set(:Table, Module.new.tap { |t| t.const_set(:HERB_TYPES, ['minor organ wound']); t.const_set(:POTION_TYPES, ['major organ scar']) })
      herbs.const_set(:Sack, Module.new { define_singleton_method(:herb_in_hand) { nil } })
      stub_const('EO::Herbs', herbs)
      expect { mod.stock_herbs }.to raise_error(SystemExit)
    end

    it 'reads the kit on a run whose sack is new, and stocks the solid doses apart' do
      stock(sack_double(kit: true))
      expect(calls).to eq([:analyze, [:stock_action, :edible]])
    end

    it 'stocks a plain sack with the forms together' do
      stock(sack_double(kit: false))
      expect(calls).to eq([:analyze, [:stock_action, nil]])
    end
  end
end
