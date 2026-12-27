# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/help'

RSpec.describe 'EO.help' do
  let(:shown) { [] }

  before do
    out = shown
    stub_const('Script', Module.new do
      define_singleton_method(:current) { Struct.new(:name).new('eloot') }
      define_singleton_method(:version) { |name| name == 'eloot' ? '3.0.4' : nil }
    end)
    $lich_char = ';'
    EO.define_singleton_method(:respond) { |text = ''| out << text.to_s }
  end

  after { EO.singleton_class.remove_method(:respond) }

  def table = shown[1].lines.map(&:rstrip)

  it 'puts ;script before each command, and the script alone for a row with none' do
    EO.help([['setup', 'UI configuration tool'], ['', 'Loots the room'], [nil, 'Same']])
    expect(table).to include('| ;eloot setup | UI configuration tool |', '| ;eloot       | Loots the room        |', '| ;eloot       | Same                  |')
    shown.clear
    EO.help([['', 'Loots the room']], title: 'x')
    expect(table).to include('| ;eloot | Loots the room |') # no space left after the name
  end

  it "titles the table with the script's name and version, or the title given" do
    EO.help([['load', 'Reloads all settings']])
    expect(table[1]).to match(/\A\|\s+Eloot ver 3\.0\.4\s+\|\z/)
    shown.clear
    EO.help([['load', 'Reloads all settings']], title: 'Other')
    expect(table[1]).to match(/\A\|\s+Other\s+\|\z/)
  end

  it 'centres a row that is a line of text across both columns, and passes a separator on' do
    EO.help([['setup', 'UI configuration tool'], :separator, '* mark it *'])
    rules = table.grep(/\A\+-+/)
    expect(rules.size).to eq(4) # top, under the title, the separator, bottom
    left, right = table.grep(/mark it/).first.match(/\A\|( +)\* mark it \*( +)\|\z/).captures.map(&:size)
    expect((left - right).abs).to be <= 1
    expect(left).to be > 5
  end

  it 'leaves an empty line before and after the table' do
    EO.help([['load', 'Reloads all settings']])
    expect([shown.first, shown.last]).to eq(['', ''])
    expect(shown.size).to eq(3)
  end
end
