# frozen_string_literal: true

require_relative 'eo_helper'
require_relative 'game_text_helper'
require_relative '../../scripts/eo/command'
require_relative '../../scripts/eo/town/locksmith'

# The locksmith pool's patterns against the game's own lines
# (spec/fixtures/game/locksmith.txt). GIVE and ASK FOR RETURN are read with
# dothistimeout, which sees the stripped line; ASK ABOUT LIST is read with
# EO.command (Lich::Util.issue_command), which sees the raw XML.
RSpec.describe EO::Locksmith::Pool, 'on real locksmith pool lines' do
  let(:pool) { described_class }
  let(:worker) { Struct.new(:id).new('300301') }

  def line(text) = GameText.line('locksmith', text)

  # dothistimeout answers with each line in turn, as the script sees it
  def answers(*texts)
    replies = texts.map { |t| GameText.stripped(line(t)) }
    allow(pool).to receive(:dothistimeout) { replies.shift }
  end

  describe 'GIVE' do
    ['open a <a exist="393693867"', 'You want a locksmith to open an <a', '500 silvers has been recorded.  We',
     "You don't have enough silver on you!", 'try that again with a box in your right hand'].each do |text|
      it "ends the answer on #{text.inspect}, raw or stripped" do
        expect(line(text)).to match(pool::GIVE)
        expect(GameText.stripped(line(text))).to match(pool::GIVE)
      end
    end
  end

  describe 'TAKEN and NO_BOX' do
    it 'are the whole line, with or without the fee, and not those words in other text' do
      taken = ['500 silvers has been recorded.  We', 'silver fee has been collected'].map { |text| GameText.stripped(line(text)) }
      expect(taken).to all(match(pool::TAKEN))
      expect(taken.map { |text| text[pool::TAKEN, 1] }).to eq(%w[500 300])
      expect("Someone says, \"#{taken.first}\"").not_to match(pool::TAKEN)
      expect("#{taken.first} Extra.").not_to match(pool::TAKEN)
      no_box = GameText.stripped(line('try that again with a box in your right hand'))
      expect(no_box).to match(pool::NO_BOX)
      expect("#{no_box} Extra.").not_to match(pool::NO_BOX)
    end
  end

  describe '.give' do
    it 'reads the fee-and-tip total from the first answer' do
      answers('totaling 2,657', '500 silvers has been recorded.  We')
      expect(pool.give(worker, '3 percent')).to have_attributes(outcome: :deposited, silver: 2657)
    end

    it 'calls a box with the fee (asked, then taken and the fee collected) deposited, for the total' do
      answers('totaling 1,857', 'the 1,557 silver fee has been collected')
      expect(pool.give(worker, 300)).to have_attributes(outcome: :deposited, silver: 1857)
    end

    # Every box has had a fee since February 2026; this January answer had none.
    it 'calls a box with no fee (a January answer) deposited, for the tip the worker recorded' do
      answers('open a <a exist="393693867"', '500 silvers has been recorded.  We')
      expect(pool.give(worker, 500)).to have_attributes(outcome: :deposited, silver: 500)
    end

    it 'does not call a box deposited on the first answer alone: the worker has to take it' do
      sent = []
      first = GameText.stripped(line('totaling 2,657'))
      allow(pool).to receive(:dothistimeout) { |command, *| (sent << command) && (sent.size == 1 ? first : nil) }
      expect(pool.give(worker, '3 percent')).to have_attributes(outcome: :none, silver: nil)
      expect(sent).to eq(['give #300301 3 percent', 'give #300301 3 percent confirm'])
    end

    it 'stops at once, without confirming, when there is no box in the right hand' do
      sent = []
      no_box = GameText.stripped(line('try that again with a box in your right hand'))
      allow(pool).to receive(:dothistimeout) { |command, *| (sent << command) && no_box }
      expect(pool.give(worker, 500).outcome).to eq(:none)
      expect(sent).to eq(['give #300301 500'])
    end

    it 'calls "You don\'t have enough silver on you!" short, though the first answer gave a total' do
      answers('totaling 2,657', "You don't have enough silver on you!")
      expect(pool.give(worker, '3 percent').outcome).to eq(:short)
    end
  end

  describe 'RETURN and .take_one' do
    it 'ends the answer on "Alright, here\'s your ... back." and on "We don\'t have any boxes ready for you."' do
      expect(GameText.stripped(line("Alright, here's your"))).to match(pool::RETURN)
      expect(GameText.stripped(line("We don't have any boxes ready"))).to match(pool::RETURN)
    end

    it 'takes nothing when no box is ready' do
      answers("We don't have any boxes ready")
      expect(pool.take_one(worker)).to eq(:none)
    end

    it 'does not end on the list answer' do
      expect(GameText.stripped(line("here's the list of boxes"))).not_to match(pool::RETURN)
    end
  end

  describe 'LIST_HEADER and .list_counts' do
    let(:list) { GameText.lines('locksmith').drop_while { |l| !l.include?("here's the list of boxes") } }

    it 'knows the list header and the empty answer' do
      expect(line("here's the list of boxes")).to match(pool::LIST_HEADER)
      expect(line("You haven't given us any boxes")).to match(pool::LIST_HEADER)
      expect(pool.list_counts([line("You haven't given us any boxes")])).to eq([0, 0])
    end

    it 'counts five boxes, three ready, in the stripped list (reget)' do
      expect(pool.list_counts(list.map { |l| GameText.stripped(l) })).to eq([5, 3])
    end

    it 'counts the ready boxes in the raw XML list (EO.command)' do
      expect(pool.list_counts(list)).to eq([5, 3])
    end

    it 'reads the ready line whole, by any worker, and not those words in other text' do
      ["     It is ready to be <d cmd='ASK attendant TO RETURN'>RETURNED</d>.",
       "     It is ready to be <d cmd='ASK scoundrel TO RETURN'>RETURNED</d>.",
       "     It is ready to be <d cmd='ASK worker TO RETURN'>RETURNED</d>.",
       '     It is ready to be RETURNED.'].each { |text| expect(text).to match(pool::READY) }
      ['     It is waiting to be worked on.', 'Someone says, "It is ready to be RETURNED."',
       '     It is ready to be RETURNED. Hurry.'].each { |text| expect(text).not_to match(pool::READY) }
    end

    it 'has depth leave the ready boxes out of what is waiting, from the list as EO.command reads it' do
      allow(EO).to receive(:command).and_return(list + ['<prompt time="1767588710">&gt;</prompt>'])
      expect(pool.depth(worker)).to eq([2, true])
    end
  end
end
