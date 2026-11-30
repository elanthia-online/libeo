# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/guild/tables'
require_relative '../../scripts/eo/guild/policy'
require_relative '../../scripts/eo/guild/npcs'
require_relative '../../scripts/eo/guild/taskmaster'

# The taskmaster dialogue against a scripted game: fput answers from a list,
# the task state and bounty text are set by the example as the asks go by.
RSpec.describe EO::Guild::Taskmaster do
  let(:sent) { [] }
  let(:messages) { [] }

  before do
    spec = self
    @replies = []
    @type = :none
    @bounty = 'You are not currently assigned a task.'
    @after_ask = nil
    stub_const('Lich::Messaging', Module.new { define_singleton_method(:msg) { |k, t| spec.messages << [k, t] } })
    stub_const('Bounty', Class.new { define_singleton_method(:type) { spec.instance_variable_get(:@type) } })
    stub_const('Effects::Buffs', Class.new { def self.active?(_) = false })
    allow(EO::Guild::NPCs).to receive(:taskmaster).and_return('Taskmaster')
    allow(EO).to receive(:settle)
    described_class.define_singleton_method(:checkbounty) { spec.instance_variable_get(:@bounty) }
    described_class.define_singleton_method(:fput) do |cmd|
      spec.sent << cmd
      spec.instance_variable_get(:@after_ask)&.call
      spec.instance_variable_get(:@replies).shift || ''
    end
    # the waits go by the clock, so a sleep moves it: three seconds of
    # waiting for an answer pass at once
    clock = [Time.now]
    allow(Time).to receive(:now) { clock.first }
    described_class.define_singleton_method(:sleep) { |seconds| clock[0] += seconds.to_f }
  end

  after do
    %i[checkbounty fput sleep].each { |m| described_class.singleton_class.remove_method(m) }
  end

  it 'asks for a task until one is held' do
    @after_ask = -> { @type = :cull; @bounty = 'You have been tasked to suppress kobold activity.' }
    expect(described_class.ask(:get)).to eq(:done)
    expect(sent).to eq(['ask Taskmaster about bounty'])
  end

  it 'asks for the boosted type while a boost runs' do
    stub_const('Effects::Buffs', Class.new { def self.active?(_) = true })
    @after_ask = -> { @type = :cull; @bounty = 'tasked' }
    described_class.get(EO::Guild::TaskPolicy.new(boost_type: 'culling'))
    expect(sent).to eq(['ask Taskmaster about bounty culling'])
    sent.clear
    @type = :none
    described_class.get(EO::Guild::TaskPolicy.new(boost_type: 'Any'))
    expect(sent).to eq(['ask Taskmaster about bounty'])
  end

  it 'asks twice for a removal and stops once no task is held' do
    @type = :cull
    @bounty = 'tasked'
    asks = 0
    @after_ask = lambda do
      asks += 1
      next unless asks == 2
      @type = :none
      @bounty = 'You are not currently assigned a task.'
    end
    expect(described_class.ask(:remove)).to eq(:done)
    expect(sent).to eq(['ask Taskmaster about removal'] * 2)
  end

  it 'returns early when the taskmaster says a task is already held' do
    @replies = ['The Taskmaster says, "You have already been assigned a task, Nisugi."']
    expect(described_class.ask(:get)).to eq(:already_assigned)
  end

  it 'finds the taskmaster again when the ask reached nobody' do
    @replies = ['Who are you trying to ask?', '']
    @after_ask = lambda do
      next if sent.size < 2
      @type = :cull
      @bounty = 'tasked'
    end
    expect(described_class.ask(:get)).to eq(:done)
    expect(EO::Guild::NPCs).to have_received(:taskmaster).twice
    expect(sent.size).to eq(2)
  end

  it 'stops asking again when nobody ever answers to the name' do
    @replies = Array.new(200, 'Who are you trying to ask?')
    expect { described_class.ask(:get) }.to raise_error(EO::Guild::Error, /did not change/)
    # each of the five rounds: the ask and a few asks again, not without end
    expect(sent.size).to be <= 5 * (1 + described_class::REASKS)
  end

  it 'does not look for the taskmaster again when the search for one already gave up' do
    allow(EO::Guild::NPCs).to receive(:taskmaster).and_raise(EO::Guild::NotFound, 'searched the boat 3 times')
    expect { described_class.ask(:get) }.to raise_error(EO::Guild::NotFound, /searched the boat/)
    expect(EO::Guild::NPCs).to have_received(:taskmaster).once
  end

  it 'retries when nothing changes and gives up after five rounds with a reason' do
    expect { described_class.ask(:get) }.to raise_error(EO::Guild::Error, /did not change after 5 attempts asking the taskmaster about bounty/)
    expect(sent.size).to eq(5)
    expect(messages.count { |k, _| k == 'warn' }).to eq(4)
  end

  it 'spends a voucher after a removal only when the policy allows and no boost runs' do
    @type = :cull
    @bounty = 'tasked'
    asks = 0
    @after_ask = lambda do
      asks += 1
      if asks == 2
        @type = :none
        @bounty = 'none'
      elsif asks == 4
        @type = :cull
        @bounty = 'new task'
      end
    end
    allow(described_class).to receive(:vouchers).and_return(1)
    described_class.remove(EO::Guild::TaskPolicy.new(use_vouchers: true))
    expect(sent).to eq(['ask Taskmaster about removal'] * 2 + ['ask Taskmaster about expediting'] * 2)

    sent.clear
    asks = 0
    @type = :cull
    described_class.remove(EO::Guild::TaskPolicy.new(use_vouchers: false))
    expect(sent).to eq(['ask Taskmaster about removal'] * 2)
  end

  describe 'a voucher after a removal' do
    let(:allowed) { EO::Guild::TaskPolicy.new(use_vouchers: true) }

    # The removal is two asks; anything after them is the voucher being spent.
    def removal(policy, held: 1, boost: false, **options)
      stub_const('Effects::Buffs', Class.new { define_singleton_method(:active?) { |name| boost && name == 'Bounty Boost' } })
      allow(described_class).to receive(:vouchers).and_return(held)
      @type = :cull
      @bounty = 'tasked'
      asks = 0
      @after_ask = lambda do
        asks += 1
        (@type = :none) && (@bounty = 'none') if asks == 2
        (@type = :cull) && (@bounty = 'new task') if asks == 4
      end
      sent.clear
      described_class.remove(policy, **options)
      sent.drop(2)
    end

    it 'is spent when the policy allows, one is held and no boost runs' do
      expect(removal(allowed)).to eq(['ask Taskmaster about expediting'] * 2)
    end

    it 'is not spent when none is held' do
      expect(removal(allowed, held: 0)).to be_empty
    end

    it 'is not spent while a Bounty Boost runs, which gives the next task for nothing' do
      expect(removal(allowed, boost: true)).to be_empty
    end

    it 'is not spent when the caller only wants the task removed' do
      expect(removal(allowed, voucher: false)).to be_empty
      expect(described_class).not_to have_received(:vouchers)
    end

    it 'is not spent when the policy does not allow it' do
      expect(removal(EO::Guild::TaskPolicy.new(use_vouchers: false))).to be_empty
    end
  end

  describe 'what is held, read from the game' do
    def answers(lines)
      asked = []
      allow(EO).to receive(:command) { |command, start, **| (asked << [command, start]) && lines }
      asked
    end

    it 'counts the vouchers BOUNTY names' do
      asked = answers([%q(<a exist="-10966483" noun="Nisugi">Nisugi</a>, your Adventurer's Guild information is as follows:),
                       'You have 1,362 expedited task reassignment vouchers remaining.'])
      expect(described_class.vouchers).to eq(1362)
      expect(asked.first.first).to eq('bounty')
      expect(%q(<a exist="-10966483" noun="Nisugi">Nisugi</a>, your Adventurer's Guild information is as follows:)).to match(asked.first.last)
    end

    it 'counts no vouchers when BOUNTY names none' do
      answers([%q(<a exist="-10966483" noun="Nisugi">Nisugi</a>, your Adventurer's Guild information is as follows:)])
      expect(described_class.vouchers).to eq(0)
    end

    it 'counts the Bounty Boosts BOOST INFO names' do
      asked = answers([%q(<a exist="-10966483" noun="Nisugi">Nisugi</a>, your Login Rewards information is as follows:),
                       %q(<d cmd='boost bounty'>Bounty Boosts</d>:                  35)])
      expect(described_class.boosts).to eq(35)
      expect(asked.first.first).to eq('boost info')
      expect(%q(<a exist="-10966483" noun="Nisugi">Nisugi</a>, your Login Rewards information is as follows:)).to match(asked.first.last)
    end

    it 'counts no boosts when BOOST INFO names none' do
      answers([%q(<a exist="-10966483" noun="Nisugi">Nisugi</a>, your Login Rewards information is as follows:)])
      expect(described_class.boosts).to eq(0)
    end
  end
end
