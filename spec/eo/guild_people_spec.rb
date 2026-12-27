# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/guild/tables'
require_relative '../../scripts/eo/guild/policy'
require_relative '../../scripts/eo/guild/npcs'
require_relative '../../scripts/eo/guild/taskmaster'
require_relative '../../scripts/eo/guild/assignments'

# Finding the guild's people, and asking the one an assignment names. The
# room's objects, the walk and the bounty text are the example's; the tries
# and what ends them are the code's.
RSpec.describe EO::Guild::NPCs do
  let(:person) { Struct.new(:id, :name) }
  let(:furrier) { person.new('5', 'the furrier') }
  let(:walked) { [] }

  # @param desc [Array<Array, nil>] GameObj.room_desc at each look, the last one from then on
  # @param npcs [Array<Array, nil>] GameObj.npcs the same way
  def room_shows(desc: [nil], npcs: [nil])
    desc = desc.dup
    npcs = npcs.dup
    stub_const('GameObj', Module.new do
      define_singleton_method(:room_desc) { desc.size > 1 ? desc.shift : desc.first }
      define_singleton_method(:npcs) { npcs.size > 1 ? npcs.shift : npcs.first }
    end)
  end

  before do
    log = walked
    stub_const('Lich::Messaging', Module.new { define_singleton_method(:msg) { |*| nil } })
    allow(EO).to receive(:settle)
    allow(EO).to receive(:go2) { |place| log << place }
  end

  describe '.find' do
    it 'finds someone the room describes, or an NPC, at the first look' do
      room_shows(desc: [[furrier]])
      expect(described_class.find(/furrier/)).to eq(furrier)
      room_shows(npcs: [[person.new('1', 'a kobold'), furrier]])
      expect(described_class.find(/furrier/)).to eq(furrier)
      expect(EO).not_to have_received(:settle)
    end

    it 'looks again after a settle when the room has nobody yet' do
      room_shows(npcs: [nil, nil, [furrier]])
      expect(described_class.find(/furrier/)).to eq(furrier)
      expect(EO).to have_received(:settle).twice
    end

    it 'gives up after five looks' do
      room_shows(npcs: [[person.new('1', 'a kobold')]])
      expect { described_class.find(/furrier/) }.to raise_error(EO::Guild::NotFound, /furrier not found after 5 attempts/)
      expect(EO).to have_received(:settle).exactly(5).times
    end
  end

  describe '.taskmaster' do
    let(:boat) { EO::Guild::Tables::SAILORS_GRIEF_UIDS }

    # @param rooms [Array<Array>] [uid, tags] where the character stands, then after each walk
    def standing(*rooms)
      rooms = rooms.map { |uid, tags| Struct.new(:uid, :tags).new([uid], tags) }
      at = [0]
      stub_const('Room', Module.new { define_singleton_method(:current) { rooms[[at.first, rooms.size - 1].min] } })
      allow(EO).to receive(:go2) do |place|
        walked << place
        at[0] += 1
      end
    end

    # Lich answers nil.any? with nil; here the room with no one in it is an empty list
    before { described_class.define_singleton_method(:echo) { |*| nil } }
    after { described_class.singleton_class.remove_method(:echo) }

    it 'asks the Taskmaster in a guild, without walking when already there' do
      room_shows(npcs: [[]])
      standing([228, ['advguild']])
      expect(described_class.taskmaster).to eq('Taskmaster')
      expect(walked).to be_empty
    end

    it 'walks to the guild first from anywhere else' do
      room_shows(npcs: [[]])
      standing([100, ['town']], [228, ['advguild']])
      expect(described_class.taskmaster).to eq('Taskmaster')
      expect(walked).to eq(['advguild'])
    end

    it 'asks Halfwhistle in the Hinterwilds' do
      room_shows(npcs: [[]])
      standing([100, []], [EO::Guild::Tables::HINTERWILDS_GUILD_UID, ['advguild']])
      expect(described_class.taskmaster).to eq('Halfwhistle')
    end

    it 'asks Seldit on the boat where he stands' do
      room_shows(npcs: [[person.new('9', 'First Mate Seldit')]])
      standing([boat.first, []])
      expect(described_class.taskmaster).to eq('Seldit')
      expect(walked).to be_empty
    end

    it 'goes through the boat until Seldit is in the room' do
      room_shows(npcs: [[], [], [], [person.new('9', 'First Mate Seldit')]])
      standing([boat.first, []])
      expect(described_class.taskmaster).to eq('Seldit')
      expect(walked).to eq(boat.first(3).map { |uid| "u#{uid}" })
    end

    it 'gives up after three times round the boat' do
      room_shows(npcs: [[]])
      standing([boat.first, []])
      expect { described_class.taskmaster }.to raise_error(EO::Guild::NotFound, /searched the boat 3 times/)
      expect(walked.size).to eq(boat.size * 3)
    end
  end
end

RSpec.describe EO::Guild::Assignments do
  let(:furrier) { Struct.new(:id, :name).new('5', 'the furrier') }
  let(:asked) { [] }
  let(:warned) { [] }
  let(:walked) { [] }

  # @param changes_at [Integer, nil] the ask the bounty text changes after; never when nil
  def ask(changes_at:, town: "Wehnimer's Landing")
    log = asked
    warnings = warned
    square = double('square', find_nearest_by_tag: 405)
    allow(EO::Guild::Tables).to receive(:town_room) { |name| square if name == "Wehnimer's Landing" }
    allow(EO).to receive(:go2) { |place| walked << place }
    allow(EO).to receive(:settle)
    stub_const('Lich::Messaging', Module.new { define_singleton_method(:msg) { |_kind, text| warnings << text } })
    allow(EO::Guild::Taskmaster).to receive(:changed?) { log.size == changes_at }
    described_class.define_singleton_method(:checkbounty) { 'the task' }
    described_class.define_singleton_method(:fput) { |command| log << command }
    described_class.ask(:furrier, town: town)
  ensure
    %i[checkbounty fput].each { |name| described_class.singleton_class.remove_method(name) }
  end

  it 'walks to the furrier of the town and asks once when the task changes' do
    allow(EO::Guild::NPCs).to receive(:find).with(EO::Guild::Tables::FURRIER_NAMES).and_return(furrier)
    expect(ask(changes_at: 1)).to be(true)
    expect(walked).to eq([405])
    expect(asked).to eq(['ask #5 about bounty'])
    expect(warned).to be_empty
  end

  it 'asks again, saying so, until the task changes' do
    allow(EO::Guild::NPCs).to receive(:find).and_return(furrier)
    expect(ask(changes_at: 3)).to be(true)
    expect(asked.size).to eq(3)
    expect(warned).to eq(['Bounty type did not change, retrying (attempt 1)...', 'Bounty type did not change, retrying (attempt 2)...'])
  end

  it 'gives up after five asks that changed nothing' do
    allow(EO::Guild::NPCs).to receive(:find).and_return(furrier)
    expect { ask(changes_at: nil) }
      .to raise_error(EO::Guild::Error, 'the bounty did not change after 5 attempts asking the furrier')
    expect(asked.size).to eq(5)
  end

  it 'does not look again for someone who is not there' do
    allow(EO::Guild::NPCs).to receive(:find).and_raise(EO::Guild::NotFound, 'NPC furrier not found after 5 attempts')
    expect { ask(changes_at: 1) }.to raise_error(EO::Guild::NotFound, /not found after 5 attempts/)
    expect(EO::Guild::NPCs).to have_received(:find).once
    expect(asked).to be_empty
  end

  it 'names a town it has no square for' do
    expect { ask(changes_at: 1, town: 'Atlantis') }.to raise_error(EO::Guild::Error, 'no town square known for "Atlantis"')
    expect(walked).to be_empty
  end
end
