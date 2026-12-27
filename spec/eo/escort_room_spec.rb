# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/guild/tables'
require_relative '../../scripts/eo/guild/escort_routes'
require_relative '../../scripts/eo/guild/escort'

# What an escort does about a room: whom it fights, whom it leaves alone,
# and when it stops for the player. The room is a list of creatures, players
# and things; the attack script "kills" what it is started on.
RSpec.describe EO::Guild::Escort::Walk, 'in a room' do
  let(:npc) { Struct.new(:id, :name, :noun, :status, :type) }
  let(:pc) { Struct.new(:id, :noun, :status) }
  let(:thing) { Struct.new(:id, :name, :noun) }
  let(:bandit) { npc.new('11', 'a scruffy bandit', 'bandit', nil, 'bandit') }
  let(:troll) { npc.new('12', 'a hill troll', 'troll', nil, 'aggressive npc') }
  let(:room) { { npcs: [], pcs: [], loot: [], attackers: [], justice: 'There is no justice other than your own out here.' } }
  let(:did) { [] }
  let(:trip) { EO::Guild::Escort::Trip.new(pickup_room: 1, start_town: "Wehnimer's Landing", destination: 'Icemule Trace') }

  before do
    here = room
    stub_const('GameObj', Module.new do
      define_singleton_method(:npcs) { here[:npcs] }
      define_singleton_method(:pcs) { here[:pcs] }
      define_singleton_method(:loot) { here[:loot] }
    end)
    stub_const('XMLData', Struct.new(:room_count).new(7))
    stub_const('UserVars', Module.new { define_singleton_method(:attacked_me) { here[:attackers] } })
    stub_const('Char', Struct.new(:name).new('Nisugi'))
  end

  def walk(ambush: nil, **policy)
    known = (room[:npcs] + [bandit, troll]).map(&:name).uniq
    walk = described_class.new(trip: trip, policy: EO::Guild::Escort::Policy.new(targetable: known, **policy))
    walk.instance_variable_set(:@ambush, ambush)
    log = did
    here = room
    walk.define_singleton_method(:start_script) do |name, ids, _options|
      log << [name, ids]
      here[:npcs].reject! { |n| ids.include?(n.id) }
      here[:pcs].reject! { |p| ids.include?(p.id) }
    end
    walk.define_singleton_method(:running?) { |_name| false }
    walk.define_singleton_method(:wait_while) { |&_block| nil }
    walk.define_singleton_method(:clear) { [] }
    walk.define_singleton_method(:checkrt) { 0 }
    walk.define_singleton_method(:checkcastrt) { 0 }
    # each round of the room check ends on a sleep: one that goes on is a failure, not a hang
    rounds = 0
    walk.define_singleton_method(:sleep) { |_seconds| (rounds += 1) > 20 and raise 'the room check never ended' }
    walk.define_singleton_method(:puts) { |text| log << [:said, text.strip] }
    walk.define_singleton_method(:monsterbold_start) { '' }
    walk.define_singleton_method(:monsterbold_end) { '' }
    walk.define_singleton_method(:pause_script) do
      log << :paused
      here[:npcs].clear
    end
    walk.define_singleton_method(:dothistimeout) do |command, _seconds, _pattern|
      log << command
      here[:justice]
    end
    walk
  end

  def check(...)
    walk(...).send(:check_room)
    did
  end

  it 'starts the attack script on a creature when no one else is here' do
    room[:npcs] << troll
    expect(check(attack_script: 'bigshot')).to eq([['bigshot', ['12']]])
  end

  it 'stops for the player, with a word, when there is no attack script' do
    room[:npcs] << troll
    expect(check).to eq([[:said, 'Kill!'], :paused])
  end

  it "leaves another player's creature alone" do
    room[:npcs] << troll
    room[:pcs] << pc.new('-1', 'Someone', nil)
    expect(check(attack_script: 'bigshot')).to be_empty
    room[:pcs].replace([pc.new('-1', 'Someone', 'hidden')])
    expect(check(attack_script: 'bigshot')).to be_empty
  end

  it 'does not count a player who is down as someone to leave a creature to' do
    room[:npcs] << troll
    room[:pcs] << pc.new('-1', 'Someone', 'dead')
    expect(check(attack_script: 'bigshot')).to eq([['bigshot', ['12']]])
  end

  it "leaves a creature alone beside a disk whose owner is not in sight, but not beside one's own" do
    room[:npcs] << troll
    room[:loot] << thing.new('30', 'Someone disk', 'disk')
    expect(check(attack_script: 'bigshot')).to be_empty
    room[:loot].replace([thing.new('31', 'Nisugi disk', 'disk')])
    expect(check(attack_script: 'bigshot')).to eq([['bigshot', ['12']]])
  end

  it "fights with others here when the ambush was the escort's own, or when poaching is on" do
    room[:npcs] << bandit
    room[:pcs] << pc.new('-1', 'Someone', nil)
    expect(check(attack_script: 'bigshot', ambush: Struct.new(:mine).new(true))).to eq([['bigshot', ['11']]])

    did.clear
    room[:npcs] << troll
    expect(check(attack_script: 'bigshot', ambush: Struct.new(:mine).new(false))).to be_empty
    expect(check(attack_script: 'bigshot', poach: true)).to eq([['bigshot', ['12']]])
  end

  it 'leaves out the client, the weak, the dead, the disabled and what cannot be targeted' do
    room[:npcs].push(npc.new('1', 'a weary merchant', 'merchant', nil, nil), npc.new('2', 'kobold', 'kobold', nil, nil),
                     npc.new('3', 'a hill troll', 'troll', 'dead', nil), npc.new('4', 'a hill troll', 'troll', 'stunned', nil),
                     npc.new('5', 'a stone statue', 'statue', nil, nil))
    walker = walk(attack_script: 'bigshot')
    walker.instance_variable_get(:@policy).targetable.replace(['a weary merchant', 'kobold', 'a hill troll'])
    walker.instance_variable_get(:@policy).untargetable.replace(['a stone statue'])
    walker.send(:check_room)
    expect(did).to be_empty
  end

  it "fights a disabled bandit of the escort's own ambush, though not a dead one" do
    room[:npcs].push(npc.new('6', 'a scruffy bandit', 'bandit', 'stunned', 'bandit'), npc.new('7', 'a scruffy bandit', 'bandit', 'dead', 'bandit'))
    expect(check(attack_script: 'bigshot', ambush: Struct.new(:mine).new(true))).to eq([['bigshot', ['6']]])
  end

  context 'with a player here who attacked the character' do
    before do
      room[:pcs] << pc.new('-9', 'Jerk', nil)
      room[:attackers] << 'Jerk'
    end

    it 'has the attack script on them where there is no justice, asking once for the room' do
      expect(check(attack_script: 'bigshot')).to eq(['justice status', ['bigshot', ['-9']]])
    end

    it 'leaves them alone where justice watches' do
      room[:justice] = 'You sense that your surroundings are calm enough for the local authorities to keep the peace.'
      expect(check(attack_script: 'bigshot')).to eq(['justice status'])
    end

    it 'leaves them alone when JUSTICE STATUS gives no answer' do
      room[:justice] = nil
      expect(check(attack_script: 'bigshot')).to eq(['justice status'])
    end

    it 'does not ask in the same room twice, and asks again in the next' do
      room[:justice] = 'You sense that your surroundings are calm enough for the local authorities to keep the peace.'
      walker = walk(attack_script: 'bigshot')
      2.times { walker.send(:check_room) }
      expect(did).to eq(['justice status'])
      XMLData.room_count = 8
      walker.send(:check_room)
      expect(did).to eq(['justice status'] * 2)
    end

    it 'leaves them alone when they are dead, and never without an attack script' do
      room[:pcs].replace([pc.new('-9', 'Jerk', 'dead')])
      expect(check(attack_script: 'bigshot')).to be_empty
      room[:pcs].replace([pc.new('-9', 'Jerk', nil)])
      expect(check).to eq(['justice status'])
    end
  end

  it 'does not fight in a room where the attack script was told it is a sanctuary' do
    room[:npcs] << troll
    walker = walk(attack_script: 'bigshot')
    here = room
    log = did
    walker.define_singleton_method(:start_script) { |name, ids, _options| log << [name, ids] }
    walker.define_singleton_method(:clear) { here[:npcs].any? ? ['Spells of War cannot be cast here.'] : [] }
    walker.send(:check_room)
    expect(did).to eq([['bigshot', ['12']]])
  end
end
