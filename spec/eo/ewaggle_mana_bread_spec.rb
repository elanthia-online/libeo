# frozen_string_literal: true

require_relative '../spec_helper'
require_relative '../lic_source'

# ewaggle.lic cannot be loaded outside Lich, so Ewaggle.mana_bread is read
# from the file: bread for oneself is eaten, bread for someone else is
# dropped, and either way the wait for mana is ewaggle's own, which bails or
# turns a mana source off as it does for any other cast.
RSpec.describe 'ewaggle Ewaggle.mana_bread' do
  let(:log) { [] }

  def mana_bread(target)
    calls = log
    casting = Module.new
    casting.define_singleton_method(:drop_bread) { |resources, check: nil| calls << [:drop, resources, check&.call(:spell_203)] }
    stub_const('EO', Module.new)
    stub_const('EO::Casting', casting)
    stub_const('Char', Module.new { define_singleton_method(:name) { 'Nisugi' } })
    script = LicSource.module_with('ewaggle.lic', :mana_bread)
    script.const_set(:Ewaggle, script)
    script.const_set(:Casting, Module.new do
      define_singleton_method(:resources) { :resources }
      define_singleton_method(:check_mana) { |spell, count| calls << [:check_mana, spell, count] && :checked }
    end)
    script.define_singleton_method(:eat_bread) { |bypass_check: false| calls << [:eat, bypass_check] }
    script.mana_bread(target)
    calls
  end

  it 'eats the bread made for oneself' do
    expect(mana_bread('Nisugi')).to eq([[:eat, true]])
  end

  it "drops the bread made for someone else, waiting for mana ewaggle's own way" do
    expect(mana_bread('Ann')).to eq([[:check_mana, :spell_203, 1], [:drop, :resources, :checked]])
  end
end
