# frozen_string_literal: true

require_relative 'eo_helper'
require_relative 'game_text_helper'
require_relative '../../scripts/eo/command'
require_relative '../../scripts/eo/guild/tables'
require_relative '../../scripts/eo/herbs/table'
require_relative '../../scripts/eo/herbs/doses'
require_relative '../../scripts/eo/herbs/sack'

# A Survivalist's Kit's patterns against the game's own lines
# (spec/fixtures/game/herb_kit.txt, kit 393573219).
RSpec.describe EO::Herbs::Sack, 'on real Survivalist\'s Kit lines' do
  let(:id) { '393573219' }
  let(:kit) { described_class.new(Struct.new(:id, :name, :noun, :contents).new(id, 'leather herb kit', 'kit', [])) }
  let(:look_in) { GameText.line('herb_kit', '  The <a exist="393573219" noun="kit">kit</a> contains DOSEs') }
  let(:stock) { GameText.line('herb_kit', 'Current herb stock:') }
  let(:analyze) { GameText.lines('herb_kit').take_while { |l| !l.include?('targeting <pushBold/>acantha') }.drop(2) }

  describe 'KIT_DOSES and KIT_TINCTURES' do
    it 'find the kit and its solid herbs in the LOOK IN line' do
      expect(look_in).to match(described_class::KIT_DOSES)
      m = look_in.match(described_class::KIT_DOSES)
      expect(m[2]).to eq(id)
      expect(m[3]).to eq('kit')
      herbs = m[5].scan(described_class::KIT_ITEM)
      expect(herbs.size).to eq(13)
      expect(herbs.first.drop(1)).to eq(['393573249', 'acantha', 'acantha', '150'])
      expect(herbs.last.drop(1)).to eq(['393573242', 'sovyn', 'sovyn', '144'])
    end

    it 'find the liquid herbs on the same line, not the solid ones' do
      m = look_in.match(described_class::KIT_TINCTURES)
      herbs = m[5].scan(described_class::KIT_ITEM)
      expect(herbs.size).to eq(19)
      expect(herbs.map { |h| h[2] }).to include('rose-marrow', 'bur-clover')
      expect(herbs.first.drop(1)).to eq(['393573259', 'acantha', 'acantha', '139'])
    end

    it 'read the same lists from ANALYZE\'s "Current herb stock:" line' do
      expect(stock.match(described_class::KIT_DOSES)[5].scan(described_class::KIT_ITEM).size).to eq(13)
      expect(stock.match(described_class::KIT_TINCTURES)[5].scan(described_class::KIT_ITEM).size).to eq(19)
    end

    it 'do not take the container window line LOOK IN also sends' do
      window = GameText.line('herb_kit', "<container id='393573219'")
      expect(window).not_to match(described_class::KIT_DOSES)
      expect(window).not_to match(described_class::KIT_TINCTURES)
    end
  end

  describe 'KIT_CONTENTS' do
    it 'ends the LOOK IN answer at this kit\'s "In the kit:" line' do
      pattern = Regexp.new(format(described_class::KIT_CONTENTS.source, id))
      expect(GameText.line('herb_kit', "<container id='393573219'")).to match(pattern)
      expect(GameText.line('herb_kit', "<container id='393573219'")).not_to match(Regexp.new(format(described_class::KIT_CONTENTS.source, '1')))
    end
  end

  describe '#analyze!' do
    before { allow(EO).to receive(:command).and_return(analyze) }

    it 'knows the kit, its capacity tier and its extractor' do
      expect(kit.analyze!).to be(true)
      expect(kit.tier).to eq(5)
      expect(kit.distiller).to be(true)
    end

    it 'is no kit for the ANALYZE of a robe' do
      allow(EO).to receive(:command).and_return([GameText.line('herb_kit', 'damask robe')])
      expect(kit.analyze!).to be(false)
    end
  end

  describe '#kit_contents' do
    before do
      $eherbs_measure = {}
      allow(EO).to receive(:command).and_return([GameText.line('herb_kit', "<container id='393573219'"), look_in])
      stub_const('GameObj', Class.new do
        define_singleton_method(:new_inv) { |exist, noun, name, _| Struct.new(:id, :noun, :name).new(exist, noun, name) }
        define_singleton_method(:[]) { |_id| Struct.new(:contents).new([]) }
      end)
    end

    after { $eherbs_measure = {} }

    it 'lists 13 edible and 19 drinkable herbs with their doses' do
      items = kit.kit_contents
      expect(items[:edible].size).to eq(13)
      expect(items[:drinkable].size).to eq(19)
      expect(EO::Herbs::Doses['393573228']).to eq(10)
      expect(EO::Herbs::Doses['393573252']).to eq(108)
    end
  end

  describe '#distill' do
    def distill_with(lines)
      kit.distiller = true
      kit.survival_kit = true
      allow(EO).to receive(:command).and_return(lines)
      messages = []
      stub_const('Lich::Messaging', Module.new.tap { |m| m.define_singleton_method(:msg) { |_kind, text| messages << text } })
      allow(kit).to receive(:fput)
      [kit.distill, messages]
    end

    it 'leaves an extractor that is already at work' do
      result, messages = distill_with([GameText.line('herb_kit', 'targeting <pushBold/>acantha')])
      expect(result).to be_nil
      expect(messages.join).to include('targeting acantha')
    end

    it 'points an idle extractor ("targeting nothing") at the lowest liquid' do
      result, = distill_with(analyze)
      expect(result).to eq('acantha')
      expect(kit).to have_received(:fput).with('point #393573219 at dose acantha')
    end
  end
end
