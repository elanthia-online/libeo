# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/command'
require_relative '../../scripts/eo/guild/tables'
require_relative '../../scripts/eo/herbs/table'
require_relative '../../scripts/eo/herbs/injuries'
require_relative '../../scripts/eo/herbs/heal'

RSpec.describe EO::Herbs::Heal do
  let(:item) { Struct.new(:id, :name, :noun) }
  let(:empty) { item.new(nil, 'Empty', nil) }
  let(:acantha) { item.new('7', 'some acantha leaf', 'leaf') }
  let(:sack) { double('sack', contents: { all: [] }) }
  let(:policy) { described_class::Policy.new }
  let(:wounds) { [] }

  before do
    hands = empty
    stub_const('GameObj', Module.new do
      define_singleton_method(:right_hand) { hands }
      define_singleton_method(:left_hand) { hands }
    end)
    stub_const('Wounds', Module.new do
      define_singleton_method(:leftArm) { 0 }
      define_singleton_method(:rightArm) { 0 }
    end)
    allow(EO::Herbs::Injuries).to receive(:next_type) { |skip:, **| wounds.find { |w| skip.none? { |area| w.include?(area) } } }
    allow(described_class).to receive(:cast_spells)
    allow(EO).to receive(:settle)
    described_class.define_singleton_method(:waitrt?) { nil }
    described_class.define_singleton_method(:sleep) { |*| nil }
    stub_const('Lich::Messaging', Module.new { define_singleton_method(:msg) { |*| nil } })
  end

  # The names are the herb table's own.
  describe '.find' do
    let(:leaf) { item.new('1', 'some acantha leaf', 'leaf') }
    let(:tincture) { item.new('2', 'tincture of acantha', 'tincture') }
    let(:stem) { item.new('3', 'some aloeas stem', 'stem') }
    let(:yaba) { item.new('4', 'yabathilium fruit', 'fruit') }

    def contents(*all)
      { all: all, edible: all & [leaf, stem, yaba], drinkable: all & [tincture] }
    end

    def found(type, held, **choices)
      described_class.find(held, type, described_class::Policy.new(**choices))
    end

    it 'takes a plant before a potion, and a potion first when the policy says so' do
      held = contents(tincture, leaf)
      expect(found('blood', held)).to eq(leaf)
      expect(found('blood', held, use_potions: true)).to eq(tincture)
      expect(found('blood', contents(leaf, tincture), use_potions: true)).to eq(tincture)
    end

    it 'takes the other form when the preferred one has nothing for the type' do
      expect(found('blood', contents(stem, tincture))).to eq(tincture)
      expect(found('blood', contents(leaf), use_potions: true)).to eq(leaf)
    end

    it 'takes the herb for the type asked, and nothing when there is none' do
      held = contents(leaf, stem)
      expect(found('major head wound', held)).to eq(stem)
      expect(found('minor head wound', held)).to be_nil
    end

    it 'takes yabathilium for blood only when the policy says so, and only for blood' do
      held = contents(leaf, stem, yaba)
      expect(found('blood', held, use_yaba: true)).to eq(yaba)
      expect(found('blood', held)).to eq(leaf)
      expect(found('major head wound', held, use_yaba: true)).to eq(stem)
      expect(found('blood', contents(leaf), use_yaba: true)).to eq(leaf)
    end
  end

  describe '.dose' do
    it 'is done when there is nothing to treat' do
      expect(described_class.dose(sack: sack, policy: policy)).to eq([:done, nil])
    end

    it 'takes the herb from the sack and eats it' do
      wounds << 'blood'
      allow(described_class).to receive(:find).and_return(acantha)
      allow(sack).to receive(:take).and_return(false)
      allow(EO).to receive(:result).and_return('You take a bite of your acantha leaf.')
      used = []

      expect(described_class.dose(sack: sack, policy: policy, used: used)).to eq([:dosed, 'blood'])
      expect(EO).to have_received(:result).with('eat my leaf', anything)
      expect(used).to eq(['7'])
    end

    it 'puts the last herb back before taking the next' do
      wounds << 'blood'
      ambrominas = item.new('3', 'some ambrominas leaf', 'leaf')
      stub_const('GameObj', Module.new do
        define_singleton_method(:right_hand) { Struct.new(:id, :name, :noun).new(nil, 'Empty', nil) }
        define_singleton_method(:left_hand) { ambrominas }
      end)
      order = []
      allow(sack).to receive(:put_back) { |herb| order << [:back, herb.id] }
      allow(sack).to receive(:take) { |herb| order << [:take, herb.id] && false }
      allow(described_class).to receive(:find).and_return(acantha)
      allow(EO).to receive(:result).and_return('You take a bite of your acantha leaf.')

      described_class.dose(sack: sack, policy: policy, used: ['3'])
      expect(order).to eq([[:back, '3'], [:take, '7']])
    end

    it 'leaves what the run did not take out in the hand' do
      wounds << 'blood'
      sword = item.new('9', 'a broadsword', 'broadsword')
      stub_const('GameObj', Module.new do
        define_singleton_method(:right_hand) { sword }
        define_singleton_method(:left_hand) { Struct.new(:id, :name, :noun).new(nil, 'Empty', nil) }
      end)
      allow(sack).to receive(:put_back)
      allow(sack).to receive(:take).and_return(false)
      allow(described_class).to receive(:find).and_return(acantha)
      allow(EO).to receive(:result).and_return('You take a bite of your acantha leaf.')

      described_class.dose(sack: sack, policy: policy, used: [])
      expect(sack).not_to have_received(:put_back)
    end

    it 'skips a type the sack lacks from then on' do
      wounds.push('minor head wound', 'blood')
      allow(described_class).to receive(:find).and_return(nil)
      skip = []

      expect(described_class.dose(sack: sack, policy: policy, skip: skip)).to eq([:missing, 'minor head wound'])
      expect(skip).to eq(%w[head neck])
    end

    it 'tells the game refusing more apart from a dose' do
      wounds << 'blood'
      allow(described_class).to receive(:find).and_return(acantha)
      allow(sack).to receive(:take).and_return(false)
      allow(EO).to receive(:result).and_return("Why don't you leave some for others?")
      expect(described_class.dose(sack: sack, policy: policy).first).to eq(:enough)
    end

    # ;eherbs in <container> with buying on: the herbsack before the herbalist.
    describe 'with the own herbsack to fall back on' do
      let(:herbsack) { double('herbsack', contents: { all: [acantha] }) }
      let(:buying) { described_class::Policy.new(buy_missing: true) }
      let(:bought) { [] }
      let(:buy) { ->(type) { bought << type && nil } }

      before do
        wounds << 'blood'
        allow(described_class).to receive(:find) { |held, *| held[:all].first }
        allow(herbsack).to receive(:take).and_return(false)
        allow(EO).to receive(:result).and_return('You take a bite of your acantha leaf.')
      end

      it 'takes the herb from the herbsack, not the herbalist, and notes where it came from' do
        from = {}
        expect(described_class.dose(sack: sack, policy: buying, buy: buy, fallback: herbsack, from: from)).to eq([:dosed, 'blood'])
        expect(herbsack).to have_received(:take).with(acantha)
        expect(bought).to be_empty
        expect(from).to eq('7' => herbsack)
      end

      it 'buys when the herbsack has none either' do
        allow(herbsack).to receive(:contents).and_return({ all: [] })
        described_class.dose(sack: sack, policy: buying, buy: buy, fallback: herbsack)
        expect(bought).to eq(['blood'])
      end

      it 'does not look in the herbsack when nothing would be bought' do
        expect(described_class.dose(sack: sack, policy: policy, buy: buy, fallback: herbsack)).to eq([:missing, 'blood'])
        expect(herbsack).not_to have_received(:take)
      end

      it 'eats a herbsack herb from the hand under no_get, where the named container is eaten from' do
        no_get = described_class::Policy.new(buy_missing: true, no_get: true)
        described_class.dose(sack: sack, policy: no_get, buy: buy, fallback: herbsack)
        expect(EO).to have_received(:result).with('eat my leaf', anything)
      end

      it 'puts a herbsack herb back in the herbsack before the next' do
        stub_const('GameObj', Module.new do
          define_singleton_method(:right_hand) { Struct.new(:id, :name, :noun).new('7', 'some acantha leaf', 'leaf') }
          define_singleton_method(:left_hand) { Struct.new(:id, :name, :noun).new(nil, 'Empty', nil) }
        end)
        wounds.replace(['minor head wound'])
        allow(herbsack).to receive(:put_back)
        allow(sack).to receive(:put_back)
        described_class.dose(sack: sack, policy: buying, used: ['7'], from: { '7' => herbsack })
        expect(herbsack).to have_received(:put_back)
        expect(sack).not_to have_received(:put_back)
      end
    end
  end

  describe '.use' do
    it 'stops healing blood only once the sack has nothing for it' do
      stub_const('Char', Struct.new(:health, :max_health).new(50, 200))
      allow(described_class).to receive(:find).and_return(nil)

      result = described_class.use(sack: sack, policy: described_class::Policy.new(blood_only: true))
      expect(result.outcome).to eq(:healed)
      expect(result.missing).to eq(['blood'])
    end

    it 'doses until nothing is left, gathering what was missing' do
      wounds.push('minor head wound', 'blood')
      allow(described_class).to receive(:find) { |_contents, type, _policy| type == 'blood' ? acantha : nil }
      allow(sack).to receive(:take).and_return(false)
      allow(EO).to receive(:result) { wounds.delete('blood') && 'You take a bite of your acantha leaf.' }

      result = described_class.use(sack: sack, policy: policy)
      expect(result.outcome).to eq(:healed)
      expect(result.missing).to eq(['minor head wound'])
    end
  end
end
