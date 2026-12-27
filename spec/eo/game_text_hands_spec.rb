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

  describe 'the hands line' do
    let(:took) { line('<right exist="235206796" noun="baselard">gleaming steel baselard</right><dialogData') }
    let(:emptied) { line("<right>Empty</right><dialogData id='encum'>") }
    let(:both) { line('</dialogData><right exist="163170917" noun="opal">white opal</right><right>Empty</right>') }

    it 'takes a hand taking something for GET, as a scripted draw leaves it' do
      expect(took).to match(described_class::TOOK).and match(described_class::GET)
      expect(took).not_to match(described_class::EMPTIED)
    end

    it 'takes a hand left empty for PUT, as a scripted stow leaves it' do
      expect(emptied).to match(described_class::EMPTIED).and match(described_class::PUT)
      expect(emptied).not_to match(described_class::TOOK)
    end

    it 'finds the hands behind the encumbrance dialog on the same line' do
      expect(both).to match(described_class::TOOK).and match(described_class::EMPTIED)
    end

    it 'ends an answer at the hands line' do
      [took, emptied, both].each { |l| expect(l).to match(described_class::HAND_DONE) }
    end

    it 'does not take a hand tag that room text carries' do
      quoted = %(Nisugi says, "#{emptied[0, 20]}" and #{took[0, 70]})
      [described_class::TOOK, described_class::EMPTIED, described_class::HAND_DONE].each do |pattern|
        expect(quoted).not_to match(pattern)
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
