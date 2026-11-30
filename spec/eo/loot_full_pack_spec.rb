# frozen_string_literal: true

require_relative 'eo_helper'
%w[command inventory/containers inventory/hands town/town inventory/items inventory/boxes inventory/carry inventory/stow
   loot loot/context loot/pickup loot/floor loot/pass loot/handler].each { |file| require_relative "../../scripts/eo/#{file}" }

# A full pack, over the real Floor, Handler, Pickup and Stow with a stand-in
# game: what a script driving the pass is told. The other loot specs each
# fake the layer below the one they test, and none of them saw this.
RSpec.describe EO::Loot::Pass, 'over the library hands with a full pack' do
  let(:thing) do
    Struct.new(:id, :name, :type, :contents, :noun, :status, keyword_init: true) do
      def empty? = false
    end
  end
  let(:sack) { thing.new(id: '2', name: 'leather sack', contents: []) }
  let(:chest) { thing.new(id: '50', name: 'silver chest', type: 'box', contents: []) }
  let(:trunk) { thing.new(id: '51', name: 'iron trunk', type: 'box', contents: []) }
  let(:ruby) { thing.new(id: '52', name: 'blue ruby', type: 'gem', contents: []) }
  let(:rock) { thing.new(id: '53', name: 'grey rock', type: 'junk', contents: []) }
  let(:none) { thing.new(id: nil, name: 'Empty') }
  let(:sent) { [] }
  let(:floor_items) { [] }
  let(:hand_pair) { [none, none] }
  let(:snapshot) { [nil] }
  let(:settings) { { loot_types: %w[gem box], crumbly: [], unlootable: [], sell_loot_types: [], loot_stance: 'none', auto_close: [] } }
  let(:stow) { EO::Stow.new(bags: { default: sack }) }
  let(:context) do
    EO::Loot::Context.new(settings: settings, stow: stow, loot_exclude_regex: /\bnever\b/, loot_keep_regex: /\bkeeper\b/,
                          critter_exclude_regex: /\bnever\b/, allowed_special_types: %w[box], look_regex: /look/, put_regex: /You/,
                          original_readylist: [], say: ->(type:, text:) {})
  end
  let(:handler) do
    log = sent
    EO::Loot::Handler.new(context, command: ->(cmd, _re, **) { log << cmd && [] }, inventory: -> { [] }, wait_for_disk: -> {})
  end
  let(:floor) do
    log = sent
    snap = snapshot
    EO::Loot::Floor.new(context, hands: handler, command: ->(cmd, _re, **) { log << cmd && [] },
                                 result: ->(*) {}, decurse: ->(_item) { true }, unlootable: ->(_item) {}, toss: ->(*, **) { true },
                                 snapshot: -> { snap.first })
  end
  let(:pass) do
    described_class.new(context, floor: floor, hands: handler, corpses: [], stance: ->(_name) {}, coin_hand: -> {}, return_hands: -> {})
  end

  before do
    items = floor_items
    pair = hand_pair
    stub_const('GameObj', Module.new do
      define_singleton_method(:loot) { items.empty? ? nil : items }
      define_singleton_method(:right_hand) { pair[0] }
      define_singleton_method(:left_hand) { pair[1] }
      define_singleton_method(:inv) { [] }
    end)
    bag = sack
    stub_const('StowList', Module.new { define_singleton_method(:stow_list) { { default: bag } } })
    stub_const('Stats', Module.new { define_singleton_method(:level) { 50 } })
    stub_const('Bounty', Module.new { define_singleton_method(:task) { Struct.new(:heirloom?).new(false) } })
    stub_const('Spell', Class.new { define_singleton_method(:[]) { |_name| Struct.new(:active?).new(false) } })
    stub_const('Char', Module.new { define_singleton_method(:name) { 'Nisugi' } })
    stub_const('Room', Module.new { define_singleton_method(:current) { Struct.new(:id).new(1) } })
    allow(EO).to receive(:settle)
    allow(EO::Carry).to receive(:observe)
    log = sent
    # the game: a _drag from the floor into a bag with no room picks the item
    # up and then refuses the put, as the logs have it
    allow(EO).to receive(:command) do |cmd, _re, **|
      log << cmd
      item = cmd =~ /\A_drag #(\d+) #2\z/ && items.find { |i| i.id == Regexp.last_match(1) }
      next [] unless item

      items.delete(item)
      pair[0].id.nil? ? pair[0] = item : pair[1] = item
      ["You pick up a #{item.name}.", "Your #{item.name.split.last} won't fit in the leather sack."]
    end
    allow(EO::Hands).to receive(:holding?) { |obj| pair.any? { |hand| hand.id && hand.id == obj&.id } }
    allow(EO::Hands).to receive(:free_hand).and_return(:free)
    allow(EO::Containers).to receive(:listed?).and_return(true)
    allow(EO::Containers).to receive(:closed?).and_return(false)
    [EO::Loot::Floor, described_class, EO::Loot::Pickup, EO::Stow, EO::Loot::Handler].each do |klass|
      klass.send(:define_method, :waitrt?) { nil }
      klass.send(:define_method, :stunned?) { false }
      klass.send(:define_method, :sleep) { |_seconds = nil| nil }
      klass.send(:define_method, :checkright) { false }
      klass.send(:define_method, :checkleft) { false }
    end
  end

  after do
    [EO::Loot::Floor, described_class, EO::Loot::Pickup, EO::Stow, EO::Loot::Handler].each do |klass|
      %i[waitrt? stunned? sleep checkright checkleft].each { |name| klass.send(:remove_method, name) if klass.method_defined?(name, false) }
    end
  end

  # the bag has 5 lbs of room, by the inventory feed
  def weigh(pounds_by_id)
    weights = pounds_by_id.transform_values { |pounds| Struct.new(:total_weight, :space_left).new(pounds, nil) }
    weights['2'] = Struct.new(:total_weight, :space_left).new(60, 5)
    snap = Object.new
    snap.define_singleton_method(:[]) { |id| weights[id] }
    snap.define_singleton_method(:worn) { [] }
    snapshot[0] = snap
  end

  def steps
    pass.start
    taken = []
    taken << [pass.step, pass.last&.name] until taken.last&.first == :done || taken.size > 10
    pass.finish
    taken
  end

  it 'says :no_room, naming the item, when the bag refuses it and it is left in the hand' do
    floor_items.push(chest)
    expect(steps.first).to eq([:no_room, 'silver chest'])
    expect(hand_pair.map(&:name)).to eq(['silver chest', 'Empty'])
  end

  it 'says :no_room for an item too heavy by the feed, which is never picked up' do
    weigh('50' => 40)
    floor_items.push(chest)
    expect(steps.first).to eq([:no_room, 'silver chest'])
    expect(sent.grep(/_drag/)).to be_empty
    expect(floor_items).to eq([chest])
    expect(hand_pair.map(&:name)).to eq(%w[Empty Empty])
  end

  it 'names the second item, not the one still in hand, when the bag is known full by then' do
    floor_items.push(chest, trunk)
    expect(steps.first(2)).to eq([[:no_room, 'silver chest'], [:no_room, 'iron trunk']])
    expect(floor_items).to eq([trunk])
  end

  it 'says :no_room for an ordinary item too heavy by the feed, taken one at a time' do
    weigh('52' => 40)
    floor_items.push(ruby, rock)
    expect(steps).to include([:no_room, 'blue ruby'])
    expect(floor_items).to include(ruby)
  end
  context 'with no default bag set' do
    let(:stow) { EO::Stow.new(bags: {}) }

    it 'says :no_room for the item nothing is set to take' do
      floor_items.push(chest)
      expect(steps.first).to eq([:no_room, 'silver chest'])
      expect(floor_items).to eq([chest])
    end
  end
end
