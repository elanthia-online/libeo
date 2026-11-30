# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/travel/wander'
require_relative '../../scripts/eo/cleanse/tables'
require_relative '../../scripts/eo/cleanse/afflictions'

# What the cleanse code reads as wrong with the character (poison, a root,
# a dispellable debuff) and what it does about each: the cure cast, the
# dispel, the retreat, the way out of a stun or a web, the spell to settle
# a room. The Lich globals are stand-ins: spells, debuffs, stamina, the
# combat maneuvers and feats the character has.
module EOSpec
  # A spell: known or not, affordable while +mana+ lasts (each cast costs one).
  class FakeSpell
    attr_reader :num, :casts, :incants
    attr_accessor :mana, :active

    def initialize(num, known: true, mana: 10, active: false)
      @num = num
      @known = known
      @mana = mana
      @active = active
      @casts = 0
      @incants = []
    end

    def known? = @known
    def affordable? = @mana.positive?
    def available? = known? && affordable?
    def active? = @active

    def cast
      @casts += 1
      @mana -= 1
    end

    def force_incant(how)
      @incants << how
      @mana -= 1
    end
  end
end

RSpec.describe EO::Cleanse::Afflictions do
  let(:book) { {} }
  let(:debuffs) { [] }
  let(:buffs) { [] }
  let(:cooldowns) { [] }
  let(:cmans) { {} } # name => min rank available
  let(:feats) { {} }
  let(:stamina) { 50 }
  let(:thorned) { false }
  let(:commands) { [] }
  let(:npcs) { nil }
  let(:targets) { nil }
  let(:able) { true }

  def known(*nums, **opts)
    nums.each { |n| book[n] = EOSpec::FakeSpell.new(n, **opts) }
  end

  def effects(list) = Class.new.tap do |c|
    c.define_singleton_method(:to_h) { list.to_h { |k| [k, Time.now + 60] } }
    c.define_singleton_method(:active?) { |name| list.include?(name) }
  end

  before do
    spellbook = book
    stub_const('Spell', Class.new.tap { |c| c.define_singleton_method(:[]) { |n| spellbook[n] ||= EOSpec::FakeSpell.new(n, known: false) } })
    stub_const('Effects::Debuffs', effects(debuffs))
    stub_const('Effects::Buffs', effects(buffs))
    stub_const('Effects::Cooldowns', effects(cooldowns))
    thorns = thorned
    stub_const('Status', Class.new.tap { |c| c.define_singleton_method(:thorned?) { thorns } })
    stub_const('Lich::Gemstone::Mana', Module.new.tap { |m| m.define_singleton_method(:pulse) { |_| nil } })
    have = cmans
    stub_const('Lich::Gemstone::CMan', Module.new.tap do |m|
      m.define_singleton_method(:known?) { |name| have.key?(name) }
      m.define_singleton_method(:available?) { |name, min_rank: 1| have.fetch(name, 0) >= min_rank }
      m.define_singleton_method(:use) { |*args| (@uses ||= []) << args }
    end)
    feat = feats
    stub_const('Lich::Gemstone::Feat', Module.new.tap do |m|
      m.define_singleton_method(:available?) { |name, min_rank: 1| feat.fetch(name, 0) >= min_rank }
      m.define_singleton_method(:use) { |name| (@uses ||= []) << name }
    end)
    st = stamina
    stub_const('Char', Class.new.tap { |c| c.define_singleton_method(:stamina) { st } })
    room = [npcs, targets]
    stub_const('GameObj', Class.new.tap do |c|
      c.define_singleton_method(:npcs) { room[0] }
      c.define_singleton_method(:targets) { room[1] }
    end)
    allow(EO::Cleanse).to receive(:able_to_cast?).and_return(able)
    allow(EO).to receive(:settle)
    allow(EO).to receive(:stand)
    log = commands
    allow(described_class).to receive(:fput) { |cmd| log << cmd }
    allow(described_class).to receive(:sleep)
    allow(described_class).to receive(:checkpoison).and_return(false)
    allow(described_class).to receive(:checkdisease).and_return(false)
    allow(described_class).to receive(:checkroom).and_return(false)
    allow(described_class).to receive(:checkstunned).and_return(false)
    allow(described_class).to receive(:checkhidden).and_return(false)
  end

  describe 'what is wrong' do
    it 'is poisoned by poison or by the Wall of Thorns, and answers a boolean' do
      expect(described_class.poisoned?).to be(false)
      allow(described_class).to receive(:checkpoison).and_return(true)
      expect(described_class.poisoned?).to be(true)
    end

    context 'when thorned' do
      let(:thorned) { true }

      it('is poisoned') { expect(described_class.poisoned?).to be(true) }
    end

    context 'with no debuffs at all' do
      it 'is neither grounded nor in need of a dispel' do
        expect(described_class.grounded?).to be(false)
        expect(described_class.magical?).to be(false)
      end
    end

    context 'when rooted and confused at once' do
      let(:debuffs) { %w[Rooted Confusion] }

      it 'is both grounded and magical' do
        expect(described_class.grounded?).to be(true)
        expect(described_class.magical?).to be(true)
      end
    end

    context 'when pressed' do
      let(:debuffs) { ['Pressed'] }

      it('is grounded') { expect(described_class.grounded?).to be(true) }
    end

    context 'with a debuff a dispel does not clear' do
      let(:debuffs) { ['Wall of Thorns Poison'] }

      it('is not magical') { expect(described_class.magical?).to be(false) }
    end
  end

  describe '.curable?' do
    it 'is not curable while stunned, and makes no mana pulse' do
      known(114)
      allow(described_class).to receive(:checkstunned).and_return(true)
      expect(Lich::Gemstone::Mana).not_to receive(:pulse)
      expect(described_class.curable?(:poison)).to be(false)
    end

    it 'needs the spell known' do
      expect(described_class.curable?(:poison)).to be(false)
    end

    it 'needs the spell affordable' do
      known(114, mana: 0)
      expect(described_class.curable?(:poison)).to be(false)
      book[114].mana = 1
      expect(described_class.curable?(:poison)).to be(true)
    end

    context 'when the wounds block a cast' do
      let(:able) { false }

      it 'is not curable' do
        known(114)
        expect(described_class.curable?(:poison)).to be(false)
      end
    end

    it 'passes determination through to the wound check' do
      known(113)
      described_class.curable?(:disease, determination: true)
      expect(EO::Cleanse).to have_received(:able_to_cast?).with(determination: true)
    end
  end

  describe '.cure' do
    it 'answers :no_spell without 114' do
      expect(described_class.cure(:poison)).to eq(:no_spell)
    end

    context 'when the wounds block a cast' do
      let(:able) { false }

      it 'answers :cannot_cast' do
        known(114)
        expect(described_class.cure(:poison)).to eq(:cannot_cast)
      end
    end

    it 'answers :unaffordable and does not cast without the mana' do
      known(114, mana: 0)
      expect(described_class.cure(:poison)).to eq(:unaffordable)
      expect(book[114].casts).to eq(0)
    end

    it 'casts 114 until the poison goes' do
      known(114)
      allow(described_class).to receive(:checkpoison).and_return(true, true, false)
      expect(described_class.cure(:poison)).to eq(:cured)
      expect(book[114].casts).to eq(2)
    end

    it 'casts 113 for a disease, not 114' do
      known(113, 114)
      allow(described_class).to receive(:checkdisease).and_return(true, false)
      expect(described_class.cure(:disease)).to eq(:cured)
      expect(book[113].casts).to eq(1)
      expect(book[114].casts).to eq(0)
    end

    it 'answers :still when the mana runs out first' do
      known(114, mana: 2)
      allow(described_class).to receive(:checkpoison).and_return(true)
      expect(described_class.cure(:poison)).to eq(:still)
      expect(book[114].casts).to eq(2)
    end

    it 'does not cast when nothing is wrong' do
      known(114)
      expect(described_class.cure(:poison)).to eq(:cured)
      expect(book[114].casts).to eq(0)
    end

    it 'does not cast while stunned' do
      known(114)
      allow(described_class).to receive(:checkpoison).and_return(true)
      allow(described_class).to receive(:checkstunned).and_return(true)
      expect(described_class.cure(:poison)).to eq(:cannot_cast)
      expect(book[114].casts).to eq(0)
    end

    # the game takes no mana for a cast it refuses, so the mana never runs out
    it 'stops casting when a stun lands between casts' do
      known(114)
      allow(described_class).to receive(:checkpoison).and_return(true)
      allow(described_class).to receive(:checkstunned).and_return(false, false, true)
      expect(described_class.cure(:poison)).to eq(:still)
      expect(book[114].casts).to eq(1)
    end

    context 'when thorned' do
      let(:thorned) { true }

      it 'reads the debuff list again after each cast' do
        known(114, mana: 1)
        util = Module.new
        reads = []
        util.define_singleton_method(:issue_command) { |cmd, *, **| reads << cmd }
        stub_const('Lich::Util', util)
        expect(described_class.cure(:poison)).to eq(:still)
        expect(reads).to eq(['spell active debuff'])
      end
    end
  end

  describe '.dispel' do
    it 'answers :no_spell without a dispel' do
      expect(described_class.dispel).to eq(:no_spell)
    end

    context 'with two dispellable debuffs and one other' do
      let(:debuffs) { %w[Confusion Rooted Vertigo] }

      it 'channels the first known dispel once for each it clears' do
        known(1218, 119)
        expect(described_class.dispel).to eq(:dispelled)
        expect(book[1218].incants).to eq(['channel open', 'channel open'])
        expect(book[119].incants).to be_empty
      end

      it 'answers :unaffordable when no channel went out' do
        known(417, mana: 0)
        expect(described_class.dispel).to eq(:unaffordable)
      end
    end

    context 'with nothing to dispel' do
      it 'casts nothing' do
        known(417)
        expect(described_class.dispel).to eq(:unaffordable)
        expect(book[417].incants).to be_empty
      end
    end

    context 'when the wounds block a cast' do
      let(:able) { false }
      let(:debuffs) { ['Confusion'] }

      it 'answers :cannot_cast' do
        known(417)
        expect(described_class.dispel).to eq(:cannot_cast)
      end
    end
  end

  describe '.ungroundable? and .unground' do
    context 'with Retreat, rooted and pressed at once' do
      let(:cmans) { { 'Retreat' => 1 } }
      let(:debuffs) { %w[Rooted Pressed] }

      before { stub_const('XMLData', Class.new.tap { |c| c.define_singleton_method(:current_target_id) { '123' } }) }

      it 'retreats from each, clearing the target and putting it back' do
        expect(described_class.ungroundable?).to be(true)
        expect(described_class.unground).to eq(:retreat)
        expect(commands).to eq(['target clear', 'cman retreat', 'target #123'] * 2)
      end
    end

    context 'with Retreat and no target' do
      let(:cmans) { { 'Retreat' => 1 } }
      let(:debuffs) { ['Rooted'] }

      before { stub_const('XMLData', Class.new.tap { |c| c.define_singleton_method(:current_target_id) { nil } }) }

      it 'does not target anything after' do
        described_class.unground
        expect(commands).to eq(['target clear', 'cman retreat'])
      end
    end

    context 'with Retreat but too tired' do
      let(:cmans) { { 'Retreat' => 1 } }
      let(:debuffs) { ['Rooted'] }
      let(:stamina) { 10 }

      it 'does nothing' do
        expect(described_class.ungroundable?).to be(false)
        expect(described_class.unground).to eq(:no_means)
        expect(commands).to be_empty
      end
    end

    context 'with Escape Artist at rank 5 and rooted' do
      let(:feats) { { 'escapeartist' => 5 } }
      let(:debuffs) { ['Rooted'] }

      it 'escapes' do
        expect(described_class.unground).to eq(:escape)
        expect(Lich::Gemstone::Feat.instance_variable_get(:@uses)).to eq(['escapeartist'])
      end
    end

    context 'with Escape Artist and only pressed' do
      let(:feats) { { 'escapeartist' => 5 } }
      let(:debuffs) { ['Pressed'] }

      it 'has no way out' do
        expect(described_class.unground).to eq(:no_means)
      end
    end

    context 'with Escape Artist below rank 5' do
      let(:feats) { { 'escapeartist' => 4 } }
      let(:debuffs) { ['Rooted'] }

      it('has no way out') { expect(described_class.ungroundable?).to be(false) }
    end
  end

  describe '.stun_means' do
    let(:policy) { EO::Cleanse::Policy.new(**choices) }
    let(:choices) { {} }

    before { stub_const('Skills', Class.new.tap { |c| c.define_singleton_method(:slblessings) { 20 } }) }

    it 'has nothing when the policy allows nothing' do
      known(605, 1040, 1635)
      expect(described_class.stun_means(policy)).to be_nil
    end

    context 'when everything is allowed and known' do
      let(:choices) do
        { use_stunned_barkskin: true, use_berserk_stunned: true, use_stunned1040: true, use_1635: true,
          use_stance1: true, use_flee: true }
      end
      let(:cmans) { { 'Berserk' => 1, 'Stun Maneuvers' => 5 } }

      it 'takes barkskin first' do
        known(605, 1040, 1635)
        expect(described_class.stun_means(policy)).to eq(:barkskin)
      end

      it 'skips barkskin on its cooldown, for berserk' do
        known(605)
        cooldowns << 'Barkskin'
        expect(described_class.stun_means(policy)).to eq(:berserk)
      end

      it 'skips barkskin while it is up' do
        known(605, active: true)
        expect(described_class.stun_means(policy)).to eq(:berserk)
      end

      it 'in a creature\'s insides skips berserk and the maneuvers' do
        allow(described_class).to receive(:checkroom) { |title| title == 'Ooze, Innards' }
        expect(described_class.stun_means(policy)).to be_nil
        known(1635)
        expect(described_class.stun_means(policy)).to eq(:beseech)
      end
    end

    context 'with only the Stun Maneuvers' do
      let(:choices) { { use_stance1: true, use_stance2: true, use_flee: true, use_hide: true } }

      context 'at rank 4' do
        let(:cmans) { { 'Stun Maneuvers' => 4 } }

        it('stances') { expect(described_class.stun_means(policy)).to eq(:stance1) }
      end

      context 'at rank 2' do
        let(:cmans) { { 'Stun Maneuvers' => 2 } }

        it('has nothing') { expect(described_class.stun_means(policy)).to be_nil }
      end

      context 'at rank 5 with only hide allowed, already hidden' do
        let(:choices) { { use_hide: true } }
        let(:cmans) { { 'Stun Maneuvers' => 5 } }

        it 'has nothing' do
          allow(described_class).to receive(:checkhidden).and_return(true)
          expect(described_class.stun_means(policy)).to be_nil
        end
      end
    end

    context 'with 1040 allowed but unaffordable' do
      let(:choices) { { use_stunned1040: true } }

      it 'has nothing' do
        known(1040, mana: 0)
        expect(described_class.stun_means(policy)).to be_nil
      end
    end
  end

  describe '.unstun' do
    it 'shouts or beseeches, and answers the means' do
      expect(described_class.unstun(:shout_1040)).to eq(:shout_1040)
      expect(described_class.unstun(:beseech)).to eq(:beseech)
      expect(commands).to eq(['shout 1040', 'beseech'])
    end

    it 'communes barkskin only while still stunned' do
      described_class.unstun(:barkskin)
      expect(commands).to be_empty
      allow(described_class).to receive(:checkstunned).and_return(true, true, false)
      described_class.unstun(:barkskin)
      expect(commands).to eq(['commune barkskin'])
    end

    it 'takes the stance once standing' do
      allow(described_class).to receive(:standing?).and_return(true)
      described_class.unstun(:stance2)
      expect(Lich::Gemstone::CMan.instance_variable_get(:@uses)).to eq([%w[stunman stance2]])
    end
  end

  describe '.web_means and .unweb' do
    let(:policy) { EO::Cleanse::Policy.new(**choices) }
    let(:choices) { { use_berserk_webbed: true, use_1635: true } }

    it 'shouts 1040 first' do
      known(1040, 1635)
      expect(described_class.web_means(policy)).to eq(:shout_1040)
    end

    context 'with Berserk and the stamina' do
      let(:cmans) { { 'Berserk' => 1 } }

      it('berserks') { expect(described_class.web_means(policy)).to eq(:berserk) }

      context 'when the policy does not allow it' do
        let(:choices) { {} }

        it('has nothing') { expect(described_class.web_means(policy)).to be_nil }
      end
    end

    context 'with Berserk but 20 stamina' do
      let(:cmans) { { 'Berserk' => 1 } }
      let(:stamina) { 20 }

      it 'beseeches instead' do
        known(1635)
        expect(described_class.web_means(policy)).to eq(:beseech)
      end
    end

    context 'with only Escape Artist' do
      let(:feats) { { 'escapeartist' => 5 } }

      it 'escapes, and unweb uses the feat' do
        expect(described_class.web_means(policy)).to eq(:escape)
        expect(described_class.unweb(:escape)).to eq(:escape)
        expect(Lich::Gemstone::Feat.instance_variable_get(:@uses)).to eq(['escapeartist'])
      end
    end

    it 'unweb shouts and beseeches' do
      described_class.unweb(:shout_1040)
      described_class.unweb(:beseech)
      expect(commands).to eq(['shout 1040', 'beseech'])
    end

    it 'unweb with nil does nothing' do
      expect(described_class.unweb(nil)).to be_nil
      expect(commands).to be_empty
    end
  end

  describe '.settle_room' do
    let(:policy) { EO::Cleanse::Policy.new(use_140: true, use_619: true, use_709: true, use_919: true, use_9811: true) }
    let(:creature) { Struct.new(:noun) }

    context 'with nothing to fight (GameObj.targets nil)' do
      it 'is quiet' do
        known(140)
        expect(described_class.settle_room(policy)).to eq(:quiet)
        expect(book[140].casts).to eq(0)
      end
    end

    context 'with a creature about' do
      let(:targets) { [creature.new('troll')] }

      it 'casts Wall of Force first' do
        known(140, 619)
        expect(described_class.settle_room(policy)).to eq(:settled)
        expect(book[140].casts).to eq(1)
      end

      it 'passes over Wall of Force while it is up' do
        known(140, 619)
        buffs << 'Wall of Force'
        described_class.settle_room(policy)
        expect(book[619].casts).to eq(1)
      end

      it 'casts 709 when GameObj.npcs is nil' do
        known(709, 919)
        described_class.settle_room(policy)
        expect(book[709].casts).to eq(1)
      end

      it 'answers :no_means with nothing known' do
        expect(described_class.settle_room(policy)).to eq(:no_means)
      end

      it 'answers :settled without casting when the spell is unaffordable' do
        known(619, mana: 0)
        expect(described_class.settle_room(policy)).to eq(:settled)
        expect(book[619].casts).to eq(0)
      end

      context 'when the wounds block a cast' do
        let(:able) { false }

        it('answers :cannot_cast') { expect(described_class.settle_room(policy)).to eq(:cannot_cast) }
      end
    end

    context 'with tentacles about' do
      let(:targets) { [creature.new('kraken')] }
      let(:npcs) { [creature.new('kraken'), creature.new('tentacle')] }

      it 'passes over 709 for 919' do
        known(709, 919)
        described_class.settle_room(policy)
        expect(book[709].casts).to eq(0)
        expect(book[919].casts).to eq(1)
      end
    end
  end
end
