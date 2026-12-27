# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/command'
require_relative '../../scripts/eo/inventory/hands'

RSpec.describe EO::Hands do
  describe '.store' do
    let(:disk) { Struct.new(:id, :name, :contents).new('9', 'Nisugi disk', []) }
    let(:coffer) { Struct.new(:id, :name).new('5', 'scratched haon coffer') }
    let(:sent) { [] }

    # answer: the _drag's lines; before/after: in hand before and after it
    def store_with(answer:, before:, after:)
      held = [before]
      allow(described_class).to receive(:holding?) { held.size > 1 ? after : held.shift.tap { held << after } }
      allow(EO).to receive(:command) { |cmd, *| sent << cmd; answer }
      allow(described_class).to receive(:sleep)
      described_class.store(disk, coffer)
    end

    it 'is :stored once an item on the floor has left it, whatever the wording, with no look in the disk' do
      room = [coffer]
      stub_const('GameObj', Module.new { define_singleton_method(:loot) { room } })
      allow(EO).to receive(:command) { |cmd, *| sent << cmd; room.clear; ['Your disk takes the coffer.'] }
      allow(described_class).to receive(:holding?).and_return(false)
      expect(described_class.store(disk, coffer)).to eq(:stored)
      expect(sent).to eq(['_drag #5 #9'])
    end

    it 'does not take a put of a floor item for stored while it still lies there' do
      room = [coffer]
      stub_const('GameObj', Module.new { define_singleton_method(:loot) { room } })
      allow(EO).to receive(:command) { |cmd, *| sent << cmd; ['You put a scratched haon coffer in the disk.'] }
      allow(described_class).to receive(:holding?).and_return(false)
      allow(described_class).to receive(:sleep)
      allow(described_class).to receive(:waitrt?)
      stub_const('EO::Containers', Module.new { const_set(:LOOK, /look/) })
      expect(described_class.store(disk, coffer)).not_to eq(:stored)
    end

    it 'is :stored once an item in hand has left it, whatever the wording' do
      expect(store_with(answer: ['You drop the coffer into the disk.'], before: true, after: false)).to eq(:stored)
      expect(sent).to eq(['_drag #5 #9'])
    end

    it 'is :full on the refusal, the item still in hand' do
      expect(store_with(answer: ["It won't fit in the disk."], before: true, after: true)).to eq(:full)
    end

    # A refusal is the answer whatever became of the item: each is tried
    # with the item gone from the hand, which without the refusal is :stored.
    # The first two lines are from the January 2026 logs; the others are the
    # words the library looks for, the logs having none.
    {
      "You can't put something that you can't hold."                            => :unlootable,
      'The <a exist="5" noun="spear">heavy spear</a> crumbles and decays away.' => :crumbled,
      'The coffer crumbles into a pile of dust.'                                => :crumbled,
      'Hey, that belongs to Someone!'                                           => :not_yours,
      'That is not yours.'                                                      => :gone,
      'Get what?'                                                               => :gone,
      'I could not find what you were referring to.'                            => :gone,
      'You are unable to handle the additional load.'                           => :gone
    }.each do |line, outcome|
      it "is :#{outcome} on \"#{line.gsub(/<[^>]+>/, '')}\", though the item is no longer in hand" do
        expect(store_with(answer: [line], before: true, after: false)).to eq(outcome)
        expect(sent).to eq(['_drag #5 #9'])
      end
    end

    it 'opens a container that answered closed, tells the caller, and puts again' do
      opened = []
      answers = [["You can't put that in the disk.  It's closed!"], ['You put a scratched haon coffer in the disk.']]
      held = [true, false]
      allow(described_class).to receive(:holding?) { held.size > 1 ? held.shift : held.first }
      allow(EO).to receive(:command) { |cmd, *| sent << cmd; answers.shift }
      allow(EO).to receive(:result) { |cmd, *| sent << cmd; 'You open the disk.' }
      stub_const('EO::Containers', Module.new { const_set(:OPEN, /open/) })
      expect(described_class.store(disk, coffer, on_closed: ->(bag) { opened << bag.id })).to eq(:stored)
      expect(sent).to eq(['_drag #5 #9', 'open #9', '_drag #5 #9'])
      expect(opened).to eq(['9'])
    end

    it 'is :gone with nothing sent for no item or an empty hand' do
      allow(EO).to receive(:command) { |cmd, *| sent << cmd; [] }
      expect(described_class.store(disk, nil)).to eq(:gone)
      expect(described_class.store(disk, Struct.new(:id, :name).new(nil, 'Empty'))).to eq(:gone)
      expect(sent).to be_empty
    end

    it 'is :failed after five puts that leave the item in hand with no refusal' do
      allow(described_class).to receive(:waitrt?)
      stub_const('EO::Containers', Module.new do
        const_set(:LOOK, /look/)
        define_singleton_method(:ensure_open) { |_bag| nil }
      end)
      expect(store_with(answer: ['You fumble with the coffer.'], before: true, after: true)).to eq(:failed)
      expect(sent).to eq(['_drag #5 #9'] * 5)
    end
  end

  describe '.wear' do
    let(:sack) { Struct.new(:id, :name).new('55', 'leather sack') }

    # held: still in hand after the command; answer: the game's reply
    def wear_with(answer:, held:, worn: false)
      allow(EO).to receive(:result).and_return(answer)
      allow(described_class).to receive(:holding?).and_return(held)
      allow(described_class).to receive(:sleep)
      stub_const('GameObj', Class.new { define_singleton_method(:inv) { worn ? [Struct.new(:id).new('55')] : [] } })
      described_class.wear(sack)
    end

    it 'is :worn once the item has left the hand for the inventory' do
      expect(wear_with(answer: 'You attach a leather sack.', held: false, worn: true)).to eq(:worn)
    end

    it 'is :cant when the game says it cannot be worn and it is still in hand' do
      expect(wear_with(answer: "You can't wear that.", held: true)).to eq(:cant)
    end

    it 'is :stuck when it stays in hand with no refusal' do
      expect(wear_with(answer: nil, held: true)).to eq(:stuck)
    end

    it 'is :cant for no item or an empty hand' do
      expect(described_class.wear(nil)).to eq(:cant)
      expect(described_class.wear(Struct.new(:id, :name).new(nil, 'Empty'))).to eq(:cant)
    end
  end

  # A scripted shield or sheath answers READY and STORE in words of its own;
  # the hands line ends the wait for it, and three seconds at the most.
  describe 'the READY list' do
    let(:targe) { Struct.new(:id, :name).new('7', 'steel targe') }
    let(:sent) { [] }

    before do
      lists = { shield: targe }
      stub_const('ReadyList', Module.new do
        define_singleton_method(:ready_list) { lists }
        define_singleton_method(:store_list) { {} }
      end)
      allow(described_class).to receive(:sleep)
    end

    def answering(&holding)
      allow(EO).to receive(:command) { |cmd, regex, **opts| sent << [cmd, regex, opts]; [] }
      allow(described_class).to receive(:holding?, &holding)
    end

    it 'readies with no pause once the hand holds it, waiting at most 3 seconds for the hands line' do
      answering { true }
      expect(described_class.ready(:shield, targe)).to be(true)
      expect(sent).to eq([['ready shield', described_class::GET, { timeout: 3, end_pattern: described_class::HAND_DONE }]])
      expect(described_class).not_to have_received(:sleep)
    end

    it 'stores with no pause once the hand has let it go, waiting at most 3 seconds for the hands line' do
      answering { false }
      expect(described_class.stow_ready(:shield, targe)).to be(true)
      expect(sent).to eq([['store shield', described_class::PUT, { timeout: 3, end_pattern: described_class::HAND_DONE }]])
      expect(described_class).not_to have_received(:sleep)
    end

    it 'tries again when the hand has not changed' do
      held = [false, false, true]
      answering { held.shift }
      expect(described_class.ready(:shield, targe)).to be(true)
      expect(sent.size).to eq(2)
    end
  end
end
