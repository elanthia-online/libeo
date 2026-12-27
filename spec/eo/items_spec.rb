# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/inventory/hands'
require_relative '../../scripts/eo/inventory/containers'
require_relative '../../scripts/eo/inventory/items'

# What is done to one item. The game's side is the example's: what MARK and
# LOOK answer, what the hands hold after each command, what a cast returns.
# The lines are written to fit the patterns, not taken from a log: these
# examples hold the decisions, not the wording the game sends.
RSpec.describe EO::Items do
  let(:thing) { Struct.new(:id, :name, :type, :noun) }
  let(:empty) { thing.new(nil, 'Empty', nil, nil) }
  let(:gem) { thing.new('7', 'a cursed black opal', 'gem,cursed', 'opal') }
  let(:hands) { { right: empty, left: empty } }
  let(:sent) { [] }

  before do
    held = hands
    log = sent
    stub_const('GameObj', Module.new do
      define_singleton_method(:right_hand) { held[:right] }
      define_singleton_method(:left_hand) { held[:left] }
    end)
    allow(EO::Hands).to receive(:holding?) { |obj| [held[:right].id, held[:left].id].include?(obj.id) }
    allow(EO).to receive(:settle)
    allow(EO).to receive(:result) { |command, _pattern| log << command }
    EO::Items.define_singleton_method(:fput) { |command| log << command }
    EO::Items.define_singleton_method(:sleep) { |*| nil }
  end

  after { %i[fput sleep].each { |name| EO::Items.singleton_class.remove_method(name) } }

  def mark_answers(line)
    allow(EO).to receive(:command).with(/\Amark #\d+ status\z/, anything, silent: true, quiet: true).and_return([line])
  end

  describe '.toss' do
    before { hands[:right] = gem }

    it 'never throws away what is marked unsellable' do
      mark_answers('The black opal has been marked as unsellable.')
      expect(described_class.toss(gem, 'trash', attempts: 4)).to eq(:marked)
      expect(sent).to be_empty
    end

    it 'trashes it once when it leaves the hand' do
      mark_answers('The black opal is not marked as unsellable.')
      held = hands
      log = sent
      nothing = empty
      described_class.define_singleton_method(:fput) do |command|
        log << command
        held[:right] = nothing
      end
      expect(described_class.toss(gem, 'trash', attempts: 4)).to eq(:tossed)
      expect(sent).to eq(['trash #7'])
      expect(EO).to have_received(:settle).once
    end

    it 'tries as often as asked while it stays in the hand, and says it was kept' do
      mark_answers('The black opal is not marked as unsellable.')
      expect(described_class.toss(gem, 'drop', attempts: 3)).to eq(:kept)
      expect(sent).to eq(['drop #7'] * 3)
    end

    it 'looks at the hand ten times, without the roundtime wait, when polling' do
      mark_answers('The black opal is not marked as unsellable.')
      looks = 0
      allow(EO::Hands).to receive(:holding?) do |_obj|
        looks += 1
        true
      end
      expect(described_class.toss(gem, 'trash', poll: true)).to eq(:kept)
      expect(looks).to eq(12) # before the command, ten after it, and the one that answers
      expect(EO).not_to have_received(:settle)
    end

    it 'sends nothing for what is not in a hand' do
      mark_answers('The black opal is not marked as unsellable.')
      hands[:right] = empty
      expect(described_class.toss(gem, 'trash')).to eq(:tossed)
      expect(sent).to be_empty
    end
  end

  describe '.phase' do
    let(:casts) { [] }
    let(:box) { thing.new('3', 'a plain iron box', 'box', 'box') }

    # @param answers [Array<String>] what each cast returns
    # @param mana_for [Integer] the casts there is mana for
    def phasing(answers, known: true, mana_for: 9)
      log = casts
      spell = double('704', known?: known)
      allow(spell).to receive(:affordable?) { log.size < mana_for }
      allow(spell).to receive(:cast) do |target|
        log << target
        answers[log.size - 1]
      end
      stub_const('Spell', Module.new { define_singleton_method(:[]) { |_num| spell } })
    end

    it 'casts 704 at a box' do
      phasing(['The iron box becomes momentarily insubstantial.'])
      expect(described_class.phase(box)).to be(true)
      expect(casts).to eq(['at #3'])
    end

    it 'casts again after a hindrance, while there is mana' do
      phasing(['[Spell Hindrance for a suit of armor is 5% with current Armor Use skill, d100= 3]', '[Spell Hindrance for', 'done'])
      expect(described_class.phase(box)).to be(true)
      expect(casts.size).to eq(3)
      casts.clear
      phasing(['[Spell Hindrance for'] * 5, mana_for: 2)
      described_class.phase(box)
      expect(casts.size).to eq(2)
    end

    it 'leaves alone what is not a box, an enruned or mithril box, and any box without the spell or the mana' do
      phasing(['done'])
      expect(described_class.phase(gem)).to be(false)
      expect(described_class.phase(thing.new('4', 'an enruned gold coffer', 'box', 'coffer'))).to be(false)
      expect(described_class.phase(thing.new('5', 'a dented mithril box', 'box', 'box'))).to be(false)
      phasing(['done'], known: false)
      expect(described_class.phase(box)).to be(false)
      phasing(['done'], mana_for: 0)
      expect(described_class.phase(box)).to be(false)
      expect(casts).to be_empty
    end
  end

  describe '.unphase' do
    let(:box) { thing.new('3', 'a plain iron box', 'box', 'box') }

    before do
      log = sent
      described_class.define_singleton_method(:dothistimeout) { |command, *| log << command }
    end
    after { described_class.singleton_class.remove_method(:dothistimeout) }

    it 'hands back a solid box untouched' do
      allow(EO).to receive(:command).and_return(['You see nothing unusual.'])
      expect(described_class.unphase(box)).to eq(box)
      expect(sent).to be_empty
    end

    it 'drops a shifting box and hands back the box the hands hold after' do
      solid = thing.new('3', 'a plain iron box', 'box', 'box')
      allow(EO).to receive(:command) do |command, *|
        hands[:left] = solid if command == 'glance hands'
        ['The iron box appears to be shifting in and out of view.']
      end
      expect(described_class.unphase(box)).to equal(solid)
      expect(sent).to eq(['drop #3'])
    end
  end

  describe '.decurse' do
    let(:gauntlet) { thing.new('20', 'an eonake gauntlet', 'armor', 'gauntlet') }
    let(:casts) { [] }

    # @param mana [Array<Boolean>] whether 315 is affordable at each asking, the last from then on
    def knowing_315(known, mana: [true])
      log = casts
      mana = mana.dup
      spell = double('315', known?: known)
      allow(spell).to receive(:affordable?) { mana.size > 1 ? mana.shift : mana.first }
      allow(spell).to receive(:cast) { |target| log << target }
      stub_const('Spell', Module.new { define_singleton_method(:[]) { |_num| spell } })
      stub_const('Lich::Gemstone::Mana', Module.new { define_singleton_method(:pulse) { |num| log << [:pulse, num] } })
    end

    def gauntlet_on(side)
      allow(EO).to receive(:command).with('look #20', anything, silent: true, quiet: true)
                                    .and_return(["You are currently wearing the eonake gauntlet on your #{side} hand."])
    end

    it 'has nothing to do for what is not cursed' do
      knowing_315(true)
      expect(described_class.decurse(thing.new('8', 'a blue sapphire', 'gem', 'sapphire'))).to eq(:clean)
      expect(casts).to be_empty
    end

    it 'casts 315 at it' do
      knowing_315(true)
      expect(described_class.decurse(gem, gauntlet: gauntlet)).to eq(:cast)
      expect(casts).to eq(['at #7'])
    end

    it 'pulses for mana first when short, and says so when still short' do
      knowing_315(true, mana: [false, true])
      expect(described_class.decurse(gem)).to eq(:cast)
      expect(casts).to eq([[:pulse, 315], 'at #7'])
      casts.clear
      knowing_315(true, mana: [false])
      expect(described_class.decurse(gem, gauntlet: gauntlet)).to eq(:no_mana)
      expect(casts).to eq([[:pulse, 315]])
    end

    it 'cannot without the spell or a gauntlet' do
      knowing_315(false)
      expect(described_class.decurse(gem)).to eq(:cannot)
    end

    it 'leaves the gauntlet where it is when its hand is the empty one' do
      knowing_315(false)
      gauntlet_on('right')
      expect(described_class.decurse(gem, gauntlet: gauntlet)).to eq(:gauntlet)
      hands[:right] = thing.new('1', 'a steel falchion', 'weapon', 'falchion')
      gauntlet_on('left')
      expect(described_class.decurse(gem, gauntlet: gauntlet)).to eq(:gauntlet)
      expect(sent).to be_empty
    end

    it 'moves the gauntlet to the empty hand: off, swapped when it came off into the other, and on' do
      knowing_315(false)
      gauntlet_on('left')
      expect(described_class.decurse(gem, gauntlet: gauntlet)).to eq(:gauntlet)
      expect(sent).to eq(['remove #20', 'swap', 'wear #20'])
      sent.clear
      allow(EO).to receive(:result) do |command, _pattern|
        sent << command
        hands[:right] = gauntlet if command == 'remove #20'
      end
      expect(described_class.decurse(gem, gauntlet: gauntlet)).to eq(:gauntlet)
      expect(sent).to eq(['remove #20', 'wear #20'])
    end

    it 'cannot with both hands full, or when LOOK does not say which hand wears it' do
      knowing_315(false)
      gauntlet_on('left')
      hands[:right] = hands[:left] = thing.new('1', 'a steel falchion', 'weapon', 'falchion')
      expect(described_class.decurse(gem, gauntlet: gauntlet)).to eq(:cannot)
      hands[:right] = hands[:left] = empty
      allow(EO).to receive(:command).and_return(['You see nothing unusual.'])
      expect(described_class.decurse(gem, gauntlet: gauntlet)).to eq(:cannot)
      expect(sent).to be_empty
    end
  end

  describe EO::Items::Disk do
    let(:changes) { [] }
    let(:disk) { thing.new('-99', 'Nisugi disk', nil, 'disk') }
    let(:lich_disk) { [nil] }
    let(:hooks) { {} }

    before do
      known = lich_disk
      added = hooks
      mine = disk
      stub_const('Disk', Module.new { define_singleton_method(:mine) { known.first } })
      GameObj.define_singleton_method(:[]) { |id| mine if id == mine.id }
      stub_const('DownstreamHook', Module.new do
        define_singleton_method(:list) { added.keys }
        define_singleton_method(:add) { |name, hook| added[name] = hook }
      end)
      described_class.define_singleton_method(:sleep) { |*| nil }
    end

    after { described_class.singleton_class.remove_method(:sleep) }

    def watching(holding)
      described_class.watch(->(now) { changes << now }, current: -> { holding })
      hooks.fetch('eloot_diskintegration')
    end

    it 'passes every line on as it came' do
      hook = watching(nil)
      line = 'The <a exist="-99" noun="disk">Nisugi disk</a> disintegrates.'
      expect(hook.call(line)).to equal(line)
    end

    it 'lets go of the disk held when that one disintegrates, and not for another in the room' do
      hook = watching(disk)
      hook.call('The <a exist="-12" noun="disk">Sugiin disk</a> disintegrates.')
      expect(changes).to be_empty
      hook.call('The <a exist="-99" noun="disk">Nisugi disk</a> disintegrates.')
      expect(changes).to eq([nil])
    end

    it 'takes a disk that arrives only when none is held and Lich knows one' do
      arrives = 'Your <a exist="-99" noun="disk">Nisugi disk</a> arrives, following you dutifully.'
      watching(nil).call(arrives)
      expect(changes).to be_empty
      lich_disk[0] = disk
      hooks.clear
      watching(nil).call(arrives)
      expect(changes).to eq([disk])
      hooks.clear
      watching(disk).call(arrives)
      expect(changes).to eq([disk])
    end

    describe 'a new disk' do
      let(:appears) { 'A small circular container suddenly appears and floats rather serenely over to you.' }
      let(:room) { '<compDef id="room objs">You also see a <a exist="-99" noun="disk">Nisugi disk</a>.</compDef>' }

      before { described_class.instance_variable_set(:@expected, false) }

      it 'is taken at its message when Lich already lists it' do
        lich_disk[0] = disk
        watching(nil).call(appears)
        expect(changes).to eq([disk])
      end

      it 'is taken on the first line after its message that finds it listed, without waiting' do
        described_class.define_singleton_method(:sleep) { |*| raise 'the hook waited' }
        hook = watching(nil)
        hook.call(appears)
        expect(changes).to be_empty
        lich_disk[0] = disk
        hook.call(room)
        expect(changes).to eq([disk])
        hook.call('You swing a broadsword at a kobold!')
        expect(changes).to eq([disk])
      end

      it 'is still taken when a run starts between its message and its listing' do
        watching(nil).call(appears)
        hooks.clear
        lich_disk[0] = disk
        watching(nil).call(room)
        expect(changes).to eq([disk])
      end

      it 'is taken again after the one held disintegrates' do
        lich_disk[0] = disk
        hook = watching(disk)
        hook.call('The <a exist="-99" noun="disk">Nisugi disk</a> disintegrates.')
        hook.call(appears)
        expect(changes).to eq([nil, disk])
      end

      it 'is not looked for on other lines when none is on its way' do
        lich_disk[0] = disk
        watching(nil).call('You swing a broadsword at a kobold!')
        expect(changes).to be_empty
      end
    end

    it 'replaces a hook an earlier run added' do
      watching(nil)
      first = hooks['eloot_diskintegration']
      watching(nil)
      expect(hooks['eloot_diskintegration']).not_to equal(first)
    end

    it 'waits for the disk for the seconds given and opens it, or answers nil' do
      allow(EO::Containers).to receive(:ensure_open)
      naps = 0
      described_class.define_singleton_method(:sleep) { |*| naps += 1 }
      expect(described_class.wait(seconds: 2)).to be_nil
      expect(naps).to eq(20)
      expect(EO::Containers).not_to have_received(:ensure_open)
      lich_disk[0] = disk
      expect(described_class.wait).to eq(disk)
      expect(EO::Containers).to have_received(:ensure_open).with(disk)
    end
  end
end
