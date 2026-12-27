# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/town/locker'

# Getting into a locker, opening it and leaving. The map, the room's objects
# and what the game said after the step are the example's; which of them
# decides is the code's. The refusals are written to fit the patterns and
# are not taken from a log: the examples hold the decisions.
RSpec.describe EO::Locker do
  let(:thing) { Struct.new(:id, :noun, :name, :contents) }
  let(:room) { Struct.new(:id, :tags, :wayto) }
  let(:outside) { room.new(10, [], { '20' => 'go curtain', '30' => 'go arch' }) }
  let(:booth) { room.new(20, ['meta:che:brigatta:locker'], {}) }
  # not a booth: the map's own last step to it is not taken by hand
  let(:annex) { room.new(30, ['meta:che:brigatta:entrance_locker'], {}) }
  let(:here) { [outside] }
  let(:loot) { [] }
  let(:desc) { [] }
  let(:sent) { [] }
  let(:heard) { [] }
  let(:walked) { [] }

  before do
    at = here
    all = { 10 => outside, 20 => booth, 30 => annex }
    on_floor = loot
    described = desc
    log = sent
    said = heard
    stub_const('Room', Module.new do
      define_singleton_method(:current) { at.first }
      define_singleton_method(:[]) { |id| all[id] }
    end)
    all.each_value { |place| place.define_singleton_method(:dijkstra) { |*| [{ 20 => 10, 30 => 10 }, { 10 => 0, 20 => 1 }] } }
    stub_const('GameObj', Module.new do
      define_singleton_method(:loot) { on_floor.empty? ? nil : on_floor }
      define_singleton_method(:room_desc) { described.empty? ? nil : described }
    end)
    allow(EO).to receive(:settle)
    allow(EO).to receive(:go2) do |place|
      walked << place
      at[0] = all.fetch(place)
    end
    allow(EO).to receive(:result) { |command, _pattern| log << command }
    described_class.define_singleton_method(:reget) { |_count| said.dup }
    described_class.define_singleton_method(:sleep) { |*| nil }
  end

  after do
    %i[reget sleep move].each do |name|
      described_class.singleton_class.remove_method(name) if described_class.singleton_class.method_defined?(name, false)
    end
  end

  # @param answer [true, false, nil] what Lich's move returns
  # @param says [Array<String>] what the game says as the step is tried
  # @param lands [Room, nil] where the step takes the character
  def stepping(answer, says: [], lands: nil)
    log = sent
    said = heard
    at = here
    described_class.define_singleton_method(:move) do |way|
      log << way
      said.concat(says)
      at[0] = lands if lands
      answer
    end
  end

  describe '.enter a booth room' do
    it 'walks to the room outside and takes the last step itself' do
      stepping(true, lands: booth)
      expect(described_class.enter(booth).outcome).to eq(:entered)
      expect(walked).to eq([10])
      expect(sent).to eq(['go curtain'])
    end

    it 'is in when the walk ended inside, and unreachable when it ended anywhere else' do
      stepping(true)
      allow(EO).to receive(:go2) { here[0] = booth }
      expect(described_class.enter(booth).outcome).to eq(:entered)
      allow(EO).to receive(:go2) { here[0] = annex }
      expect(described_class.enter(booth).outcome).to eq(:unreachable)
      expect(sent).to be_empty
    end

    it 'takes a scripted step and waits for the room to change' do
      at = here
      inside = booth
      outside.wayto['20'] = -> { at[0] = inside }
      expect(described_class.enter(booth).outcome).to eq(:entered)
      outside.wayto['20'] = -> {}
      here[0] = outside
      expect(described_class.enter(booth).outcome).to eq(:refused)
    end

    it 'says the booth is taken when move answers nil, and refused when it answers false' do
      stepping(nil, says: ["You'll have to wait, Sugiin is presently using that locker booth."])
      expect(described_class.enter(booth).outcome).to eq(:in_use)
      stepping(false, says: ['You cannot go there.'])
      expect(described_class.enter(booth).outcome).to eq(:refused)
    end

    it 'says the locker is in another town from what was said since the step' do
      heard << "The attendant says your locker isn't here." # an old one, before the step
      stepping(false, says: ['An attendant stops you.'])
      expect(described_class.enter(booth).outcome).to eq(:refused)
      stepping(false, says: ["The attendant says, \"I'm sorry, your locker isn't here.\""])
      expect(described_class.enter(booth).outcome).to eq(:elsewhere)
    end

    it 'names the debt that bars the door, and goes by the other signs when nothing is owed' do
      stepping(false, says: ['The attendant says, "You will need to pay off your debt first."'])
      wealth = ['You have 12 silver with you.', 'In the back of your mind you remember you owe a debt of 1,500 silver.']
      allow(EO).to receive(:command).with('wealth quiet', anything, silent: true, quiet: true) { wealth }
      entry = described_class.enter(booth)
      expect([entry.outcome, entry.debt]).to eq([:debt, 1500])
      wealth.pop
      expect(described_class.enter(booth).outcome).to eq(:refused)
    end
  end

  describe '.enter by the opening in the room' do
    it 'is in at once in a room with a locker or a counter' do
      desc << thing.new('1', 'locker', 'a locker')
      expect(described_class.enter(annex).outcome).to eq(:entered)
      expect(walked).to eq([30])
    end

    it 'goes through the opening, curtain or tapestry here, a tapestry as an opening' do
      stepping(true)
      loot << thing.new('2', 'tapestry', 'a faded tapestry')
      expect(described_class.enter(annex).outcome).to eq(:entered)
      loot.replace([thing.new('3', 'curtain', 'a heavy curtain')])
      described_class.enter(annex)
      expect(sent).to eq(['go opening', 'go curtain'])
    end

    it "goes by the house's own way in when one is given" do
      stepping(true)
      loot << thing.new('3', 'curtain', 'a heavy curtain')
      described_class.enter(annex, way_in: 'go door')
      expect(sent).to eq(['go door'])
    end

    it 'has no way in a room with nothing to go through' do
      loot << thing.new('4', 'bench', 'a wooden bench')
      expect(described_class.enter(annex).outcome).to eq(:no_way)
    end
  end

  describe '.open' do
    let(:stash) { thing.new('50', 'chest', 'a gem chest') }
    let(:looked) { [] }

    before do
      log = looked
      allow(EO).to receive(:command) { |command, *| log << command }
    end

    it 'opens the locker once and finds the container in it' do
      loot << stash
      expect(described_class.open('gem chest')).to eq(stash)
      expect(looked).to eq(['open locker', 'look in #50'])
    end

    it 'finds it on the counter when it is not on the floor' do
      desc << thing.new('60', 'counter', 'a long counter', [stash])
      expect(described_class.open('gem chest')).to eq(stash)
      expect(looked).to eq(['open locker', 'look on #60', 'look in #50'])
    end

    it 'looks as often as asked, opening only at the first, and answers nil' do
      expect(described_class.open('gem chest', tries: 4)).to be_nil
      expect(looked).to eq(['open locker'])
      expect(EO).to have_received(:settle).exactly(5).times
    end

    it 'does not open a locker that is open already' do
      loot << stash
      described_class.open('gem chest', already_open: true)
      expect(looked).to eq(['look in #50'])
    end
  end

  describe '.leave' do
    it 'closes the locker and goes out by the opening' do
      stepping(true)
      loot << thing.new('1', 'locker', 'a locker') << thing.new('2', 'tapestry', 'a faded tapestry')
      expect(described_class.leave).to be(true)
      expect(sent).to eq(['close locker', 'go opening'])
    end

    it "goes out by the house's own way when one is given" do
      stepping(true)
      loot << thing.new('1', 'locker', 'a locker')
      expect(described_class.leave(way_out: 'go door')).to be(true)
      expect(sent).to eq(['close locker', 'go door'])
    end

    it 'closes it and stays when there is nothing to go out through' do
      loot << thing.new('1', 'locker', 'a locker')
      expect(described_class.leave).to be(false)
      expect(sent).to eq(['close locker'])
    end

    it 'does nothing where there is no locker, or at a locksmith' do
      expect(described_class.leave).to be(false)
      loot << thing.new('1', 'counter', 'a counter')
      here[0] = room.new(40, ['locksmith'], {})
      expect(described_class.leave).to be(false)
      expect(sent).to be_empty
    end
  end

  it 'orders rooms nearest first and drops those that cannot be reached' do
    expect(described_class.nearest_first([annex, booth, outside])).to eq([outside, booth])
    expect(described_class.nearest_first([])).to eq([])
  end
end
