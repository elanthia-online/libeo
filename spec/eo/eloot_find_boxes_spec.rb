# frozen_string_literal: true

require_relative '../spec_helper'
require_relative '../lic_source'

# ELoot.find_boxes: the boxes a pool trip hands in, from the box bags, the
# character's disk and, with group disks on, the group's disks in the room.
RSpec.describe 'eloot find_boxes' do
  let(:item) { Struct.new(:id, :name, :type, :contents) }
  let(:box) { ->(id) { item.new(id, "box #{id}", 'box', ['coins']) } }
  let(:looked) { [] }

  # disks: owner name => what is on it; group: the names EO::Boxes.disks gives
  def boxes(settings:, bag: [], disks: {}, group: [])
    log = looked
    mod = LicSource.module_with('eloot.lic', :find_boxes)
    bag_obj = Struct.new(:id, :contents).new('bag', bag)
    elo = Module.new
    elo.define_singleton_method(:set_selling_containers) { |**| [bag_obj] }
    elo.define_singleton_method(:msg) { |**| nil }
    elo.define_singleton_method(:data) { Struct.new(:settings).new(settings) }
    elo.define_singleton_method(:disk_contents) { disks.fetch('Nisugi', []) }
    elo.define_singleton_method(:get_command) { |*, **| ['<container'] }
    mod.const_set(:ELoot, elo)
    mod.const_set(:Inventory, Module.new { define_singleton_method(:open_single_container) { |_| nil } })
    mod.const_set(:Char, Module.new { define_singleton_method(:name) { 'Nisugi' } })
    disk = Struct.new(:id, :name)
    stub_const('Disk', Module.new { define_singleton_method(:find_by_name) { |n| disks.key?(n) ? disk.new("d-#{n}", n) : nil } })
    groupies = group
    eo_boxes = Module.new { define_singleton_method(:disks) { |group:| (group ? ['Nisugi'] + groupies : ['Nisugi']).map { |n| disk.new(nil, n) } } }
    containers = Module.new do
      define_singleton_method(:fresh_contents) do |d|
        log << d.name
        disks.fetch(d.name, [])
      end
    end
    stub_const('EO', Module.new.tap do |eo|
      eo.const_set(:Boxes, eo_boxes)
      eo.const_set(:Containers, containers)
      eo.define_singleton_method(:settle) { nil }
    end)
    mod.find_boxes.map(&:id)
  end

  it "takes the boxes on a group member's disk in the room when group disks are on" do
    found = boxes(settings: { use_disk: true, use_disk_group: true },
                  bag: [box.call(1)], disks: { 'Nisugi' => [box.call(2)], 'Dicate' => [box.call(3)] }, group: ['Dicate'])
    expect(found).to contain_exactly(1, 2, 3)
    expect(looked).to eq(['Dicate'])
  end

  it 'leaves group disks alone when group disks are off' do
    found = boxes(settings: { use_disk: true, use_disk_group: false },
                  disks: { 'Nisugi' => [box.call(2)], 'Dicate' => [box.call(3)] }, group: ['Dicate'])
    expect(found).to eq([2])
    expect(looked).to be_empty
  end

  it 'skips a group member whose disk is not in the room' do
    found = boxes(settings: { use_disk: true, use_disk_group: true },
                  disks: { 'Nisugi' => [box.call(2)] }, group: ['Zoleta'])
    expect(found).to eq([2])
    expect(looked).to be_empty
  end

  it 'takes only boxes from a group disk' do
    gem = item.new(4, 'blue ruby', 'gem', [])
    found = boxes(settings: { use_disk: true, use_disk_group: true }, disks: { 'Dicate' => [gem, box.call(5)] }, group: ['Dicate'])
    expect(found).to eq([5])
  end
end
