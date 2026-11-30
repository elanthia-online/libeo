# frozen_string_literal: true

require_relative 'eo_helper'
require_relative 'game_text_helper'
require_relative '../../scripts/eo/command'
require_relative '../../scripts/eo/inventory/hands'

# The hands' GET and PUT answers against the game's own lines
# (spec/fixtures/game/hands.txt). GET is read with dothistimeout (EO.result),
# which sees the stripped line; PUT with EO.command, which sees the raw XML.
RSpec.describe EO::Hands, 'on real get and put lines' do
  def line(text) = GameText.line('hands', text)
  def seen(text) = GameText.stripped(line(text))

  describe 'GET' do
    ['You pick up an', 'You draw the', 'You retrieve a', 'You swap your', 'You slip the', 'Get what?',
     'You need a free hand', 'You are already holding', 'You remove a'].each do |text|
      it "takes #{text.inspect}" do
        expect(seen(text)).to match(described_class::GET)
      end
    end

    it 'takes REMOVE once the container window ahead of it on the line is stripped' do
      raw = line('You remove a')
      expect(raw).to start_with('<clearContainer')
      expect(seen('You remove a')).to start_with('You remove a dented brass box from in your dwarf skin backpack.')
    end

    it 'does not take "You discreetly whisper" (a brooch, not a get)' do
      expect(seen('You discreetly whisper')).not_to match(described_class::GET)
    end
  end

  describe 'PUT' do
    ['You put a', "won't fit in", 'I could not find what you were referring to.'].each do |text|
      it "ends the answer on #{text.inspect} as the raw line" do
        expect(line(text)).to match(described_class::PUT)
      end
    end
  end

  describe 'MISSING' do
    it 'knows "Get what?" and "I could not find what you were referring to."' do
      expect(seen('Get what?')).to match(described_class::MISSING)
      expect(seen('I could not find')).to match(described_class::MISSING)
      expect(seen('You pick up an')).not_to match(described_class::MISSING)
    end
  end
end
