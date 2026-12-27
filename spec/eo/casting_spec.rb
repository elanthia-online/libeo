# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/casting'

RSpec.describe EO::Casting do
  let(:spell) { Struct.new(:circle, :results) }

  def skills(emc: 0, smc: 0, mmc: 0)
    stub_const('Skills', Class.new do
      define_singleton_method(:emc) { emc }
      define_singleton_method(:smc) { smc }
      define_singleton_method(:mmc) { mmc }
    end)
  end

  def prof(name) = stub_const('Stats', Class.new { define_singleton_method(:prof) { name } })

  it 'allows one more cast per 25 lore ranks in the circles the spell draws on' do
    prof('Wizard')
    skills(emc: 74)
    expect(described_class.max_multicast(spell.new(4))).to eq(3)
    prof('Empath')
    skills(smc: 50, mmc: 50)
    expect(described_class.max_multicast(spell.new(11))).to eq(4)
    expect(described_class.max_multicast(spell.new(1))).to eq(4)
    expect(described_class.max_multicast(spell.new(7))).to eq(1)
    prof('Warrior')
    skills(emc: 30, smc: 10)
    expect(described_class.max_multicast(spell.new(4))).to eq(2)
  end

  it 'casts at a target or at oneself and reads the answer' do
    caster = Class.new do
      attr_reader :sent

      def initialize(answers) = (@answers = answers) && (@sent = [])

      def cast(arg = nil)
        @sent << arg
        @answers.shift
      end
    end
    spell = caster.new(['[Spell Hindrance for Mage Armor]', 'You cast'])
    expect(described_class.cast(spell, target: 'Ann', multicast: 3)).to eq(:success)
    expect(spell.sent).to eq(['at Ann 3', 'at Ann 3'])
    expect(described_class.cast(caster.new(['Cast at what?']), target: 'Bob')).to eq(:bad_target)
    expect(described_class.cast(caster.new(['Spells of War cannot be cast here.']))).to eq(:refused_here)
    self_cast = caster.new(['You cast'])
    described_class.cast(self_cast, argument: 'shield')
    expect(self_cast.sent).to eq(['shield'])

    stuck = caster.new(['[Spell Hindrance for Mage Armor]'] * 5)
    expect(described_class.cast(stuck)).to eq(:hindered)
    expect(stuck.sent.size).to eq(described_class::MAX_HINDERED)
  end

  context 'when short of mana with someone watching who is not of the Council' do
    let(:sign) do
      Class.new do
        attr_reader :casts

        def initialize = @casts = 0
        def affordable? = true
        def active? = false
        def cast = @casts += 1
      end.new
    end
    let(:wanted) do
      Class.new do
        attr_accessor :affordable

        def mana_cost(**) = 10
        def affordable?(**) = affordable
      end.new
    end
    let(:walked) { [] }

    before do
      the_sign = sign
      steps = walked
      stub_const('Spell', Class.new { define_singleton_method(:[]) { |_num| the_sign } })
      stub_const('Room', Class.new { define_singleton_method(:current) { Struct.new(:id, :tags).new(steps.size, []) } })
      %i[invisible? hidden?].each { |m| described_class.define_singleton_method(m) { false } }
      %i[waitrt? waitcastrt?].each { |m| described_class.define_singleton_method(m) { nil } }
      described_class.define_singleton_method(:checkpcs) { ['Someone'] }
      allow(described_class).to receive(:safe_to_wrack?).and_return(false)
      allow(EO).to receive(:wander) { |visited| steps << visited }
      allow(EO).to receive(:go2) { |place| steps << [:back, place] }
    end

    after { %i[invisible? hidden? waitrt? waitcastrt? checkpcs].each { |m| described_class.singleton_class.remove_method(m) } }

    it 'does not wrack where it stands, and bails' do
      expect(described_class.ready(wanted, 1, described_class::Resources.new(source: :wracking, bail: true))).to eq(:bail)
      expect(sign.casts).to eq(0)
      expect(walked).to be_empty
    end

    it 'does not wrack after walking twenty rooms and finding nowhere, and comes back' do
      resources = described_class::Resources.new(source: :wracking, bail: true, wander_to_wrack: true)
      expect(described_class.ready(wanted, 1, resources)).to eq(:bail)
      expect(sign.casts).to eq(0)
      expect(walked.size).to eq(21)
      expect(walked.last).to eq([:back, 0])
    end

    # Stands in for Lich's wait_until: notes what the condition said when the
    # wait began, lets +arrive+ happen, and gives up if that did not end it.
    def waits(&arrive)
      began = []
      described_class.define_singleton_method(:wait_until) do |&condition|
        began << (condition.call ? true : false)
        arrive.call
        raise 'the wait would never end' unless condition.call
      end
      began
    end

    it 'says what it is waiting for when it waits because someone is watching' do
      said = []
      stub_const('Lich::Messaging', Module.new { define_singleton_method(:msg) { |_kind, text| said << text } })
      stub_const('Char', Class.new { define_singleton_method(:mana) { 100 } })
      began = waits { wanted.affordable = true }
      expect(described_class.ready(wanted, 1, described_class::Resources.new(source: :wracking))).to eq(:ready)
      expect(began).to eq([false])
      expect(said).to eq(['waiting for mana: someone here would see Sign of Wracking...'])
      expect(sign.casts).to eq(0)
    ensure
      described_class.singleton_class.remove_method(:wait_until)
    end

    it 'waits for mana under Council Punishment, and does not go round on spirit it cannot use' do
      said = []
      stub_const('Lich::Messaging', Module.new { define_singleton_method(:msg) { |_kind, text| said << text } })
      stub_const('Char', Class.new { define_singleton_method(:mana) { 100 } })
      the_sign = sign
      punished = Struct.new(:active?).new(true)
      stub_const('Spell', Class.new { define_singleton_method(:[]) { |num| num == 9012 ? punished : the_sign } })
      described_class.define_singleton_method(:checkprep) { 'None' }
      began = waits { wanted.affordable = true }
      expect(described_class.ready(wanted, 1, described_class::Resources.new(source: :wracking))).to eq(:ready)
      expect(began).to eq([false])
      expect(said).to eq(['waiting for mana: no Sign of Wracking under Council Punishment...'])
      expect(sign.casts).to eq(0)
    ensure
      %i[wait_until checkprep].each { |m| described_class.singleton_class.remove_method(m) if described_class.singleton_class.method_defined?(m, false) }
    end

    it 'goes on when the punishment ends before the mana comes' do
      stub_const('Lich::Messaging', Module.new { define_singleton_method(:msg) { |*| nil } })
      stub_const('Char', Class.new { define_singleton_method(:mana) { 100 } })
      the_sign = sign
      punished = Struct.new(:active?).new(true)
      stub_const('Spell', Class.new { define_singleton_method(:[]) { |num| num == 9012 ? punished : the_sign } })
      described_class.define_singleton_method(:checkprep) { 'None' }
      described_class.define_singleton_method(:checkpcs) { nil }
      allow(sign).to receive(:cast).and_wrap_original do |original|
        wanted.affordable = true
        original.call
      end
      began = waits { punished[:active?] = false }
      expect(described_class.ready(wanted, 1, described_class::Resources.new(source: :wracking))).to eq(:ready)
      expect(began).to eq([false])
      expect(sign.casts).to eq(1)
    ensure
      %i[wait_until checkprep].each { |m| described_class.singleton_class.remove_method(m) if described_class.singleton_class.method_defined?(m, false) }
    end

    it 'wracks in the room the walk found, and comes back' do
      allow(described_class).to receive(:safe_to_wrack?) { walked.size >= 3 }
      stub_const('Char', Class.new { define_singleton_method(:mana) { 100 } })
      allow(sign).to receive(:cast).and_wrap_original do |original|
        wanted.affordable = true
        original.call
      end
      resources = described_class::Resources.new(source: :wracking, wander_to_wrack: true)
      expect(described_class.ready(wanted, 1, resources)).to eq(:ready)
      expect(sign.casts).to eq(1)
      expect(walked.last).to eq([:back, 0])
    end
  end

  it 'gives the resources sensible defaults' do
    r = described_class::Resources.new(reserve: '20')
    expect([r.reserve, r.source, r.bail, r.wander_to_wrack]).to eq([20, nil, false, false])
  end
  describe 'bread for someone else' do
    let(:calls) { [] }

    before do
      log = calls
      allow(described_class).to receive(:empty_hand)
      allow(described_class).to receive(:fill_hand)
      allow(described_class).to receive(:summon_bread) { |_resources, check: nil| log << check && nil }
    end

    it "hands the caller's own wait for mana on to the summoning" do
      check = ->(_spell) { :waited }
      described_class.drop_bread(described_class::Resources.new, check: check)
      expect(calls).to eq([check])
    end

    it 'summons with the library wait when the caller gives none' do
      described_class.drop_bread
      expect(calls).to eq([nil])
    end
  end
end
