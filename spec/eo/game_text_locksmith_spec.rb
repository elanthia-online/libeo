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
    ['You want a locksmith to open a <a', 'You want a locksmith to open an <a', 'takes your chest',
     "You don't have enough silver on you!"].each do |text|
      it "ends the answer on #{text.inspect}, raw or stripped" do
        expect(line(text)).to match(pool::GIVE)
        expect(GameText.stripped(line(text))).to match(pool::GIVE)
      end
    end
  end

  describe '.give' do
    it 'reads the fee-and-tip total from the first answer' do
      answers('totaling 2,657', 'takes your chest')
      expect(pool.give(worker, '3 percent')).to have_attributes(outcome: :deposited, silver: 2657)
    end

    it 'calls a box handed in with no fee (asked, then taken) deposited' do
      pending('"takes your box" is in GIVE but not in give\'s case, and with no "totaling" in the first answer ' \
              'the outcome stays :none; eloot then does not count the box into the pool')
      answers('You want a locksmith to open a <a', 'takes your chest')
      expect(pool.give(worker, 500).outcome).to eq(:deposited)
    end

    it 'calls "You don\'t have enough silver on you!" short' do
      pending('give matches /You don\'t have that much/, the game says "You don\'t have enough silver on you!"; ' \
              'the first answer\'s "totaling" already set :deposited, so a refused box is counted as given')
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
      pending('the game sends "It is ready to be <d cmd=\'ASK attendant TO RETURN\'>RETURNED</d>."; ' \
              '/It is ready to be RETURNED\./ only matches it stripped, so depth counts ready boxes as waiting')
      expect(pool.list_counts(list)).to eq([5, 3])
    end
  end
end
