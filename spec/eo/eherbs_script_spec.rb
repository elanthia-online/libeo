# frozen_string_literal: true

require 'prism'
require_relative 'eo_helper'
require_relative '../lic_source'
require_relative '../../scripts/eo/command'
require_relative '../../scripts/eo/guild/tables'
require_relative '../../scripts/eo/herbs/table'
require_relative '../../scripts/eo/herbs/doses'
require_relative '../../scripts/eo/herbs/sack'

# eherbs.lic cannot be loaded outside Lich, so these read its methods and its
# top-level command chain out of the source with Prism: the kit read and the
# stock targets it sets, the unset-stock warning, the stop when no herbalist
# can be reached, and which branch each command line reaches.
RSpec.describe 'eherbs script' do
  # EHerbs keeps the targets twice: in data and in a class variable.
  def eherbs_double(data, sack = nil, min_stock_doses: {})
    Module.new do
      singleton_class.attr_accessor :survival_kit
      define_singleton_method(:data) { data }
      define_singleton_method(:sack) { sack }
      define_singleton_method(:min_stock_doses) { min_stock_doses }
    end
  end

  describe 'Utility.distill' do
    let(:sent) { [] }

    # A sack as each run makes it: not yet known to be a kit.
    def new_sack(carried: true)
      log = sent
      sack = EO::Herbs::Sack.new(Struct.new(:id).new('10'))
      sack.define_singleton_method(:carried?) { carried }
      sack.define_singleton_method(:analyze!) do
        log << :analyze
        @survival_kit = true
        @distiller = true
      end
      sack.define_singleton_method(:distill) { log << (@distiller && @survival_kit ? :point : :nothing) }
      sack
    end

    def distill(sack, distiller: true)
      mod = LicSource.module_with('eherbs.lic', :distill, within: 'Utility')
      mod.const_set(:EHerbs, eherbs_double({ distiller: distiller }, sack))
      mod.distill
      sent
    end

    it 'analyzes a sack this run has not looked in, so the extractor is pointed' do
      expect(distill(new_sack)).to eq(%i[analyze point])
    end

    it 'points it on every run, each with its own new sack' do
      3.times { distill(new_sack) }
      expect(sent).to eq(%i[analyze point] * 3)
    end

    it 'does not analyze a sack the run already has' do
      sack = new_sack
      sack.analyze!
      sent.clear
      expect(distill(sack)).to eq([:point])
    end

    it 'does not analyze a container that is not carried' do
      expect(distill(new_sack(carried: false))).to eq([:nothing])
    end

    it 'does nothing with Use Distiller off' do
      expect(distill(new_sack, distiller: false)).to be_empty
    end
  end

  describe 'Utility.determine_survival_kit' do
    let(:defaults) { EO::Herbs::Table::DEFAULT_DOSES }

    # A real Sack whose ANALYZE answers as the given kit, or a plain sack.
    def sack(tier: nil, distiller: false)
      s = EO::Herbs::Sack.new(Struct.new(:id).new('10'))
      s.define_singleton_method(:analyze!) do
        @survival_kit = !tier.nil?
        @tier = tier
        @distiller = tier ? distiller : false
        @survival_kit
      end
      s
    end

    def run(sacks, stock:, data: {})
      data = { stock: stock, min_stock_doses: defaults.dup, distiller: nil }.merge(data)
      eherbs = eherbs_double(data, min_stock_doses: defaults.dup)
      mod = LicSource.module_with('eherbs.lic', :determine_survival_kit, within: 'Utility')
      mod.const_set(:EHerbs, eherbs)
      Array(sacks).each { |s| mod.determine_survival_kit(s) }
      [data, eherbs]
    end

    it 'records a kit and scales every target to its tier by the percent' do
      data, eherbs = run(sack(tier: 2, distiller: true), stock: '50%')
      expect(data[:survival_kit]).to be(true)
      expect(eherbs.survival_kit).to be(true)
      expect(data[:distiller]).to be(true)
      expect(data[:stock]).to eq(50.0)
      expect(data[:min_stock_doses].values.uniq).to eq([37])
      expect(eherbs.min_stock_doses.values.uniq).to eq([37])
    end

    it 'sets distiller false for a plain sack and scales its defaults' do
      data, = run(sack, stock: 50)
      expect(data[:survival_kit]).to be(false)
      expect(data[:distiller]).to be(false)
      expect(data[:min_stock_doses]['blood']).to eq(25)
      expect(data[:min_stock_doses]['missing eye']).to eq(3)
    end

    [0, nil, ''].each do |stock|
      it "leaves the targets alone when stock is #{stock.inspect}" do
        data, = run(sack(tier: 5), stock: stock)
        expect(data[:survival_kit]).to be(true)
        expect(data[:min_stock_doses]).to eq(defaults)
      end
    end

    it 'caps a percent over 100' do
      data, = run(sack(tier: 1), stock: 250)
      expect(data[:stock]).to eq(100)
      expect(data[:min_stock_doses].values.uniq).to eq([50])
    end

    it 'replaces the targets when a borrowed tier-5 kit is followed by a tier-1 kit' do
      data, = run([sack(tier: 5), sack(tier: 1)], stock: 100)
      expect(data[:min_stock_doses].values.uniq).to eq([50])
    end
  end

  describe 'Utility.warn_unset_stock_percent' do
    def warnings(kit:, stock:)
      said = []
      mod = LicSource.module_with('eherbs.lic', :warn_unset_stock_percent, within: 'Utility')
      mod.const_set(:EHerbs, eherbs_double({ survival_kit: kit, stock: stock }))
      mod.const_set(:Script, Module.new { define_singleton_method(:current) { Struct.new(:name).new('eherbs') } })
      messaging = Module.new do
        define_singleton_method(:msg) { |_type, text| said << text }
        define_singleton_method(:make_cmd_link) { |text, _cmd| text }
      end
      mod.const_set(:Lich, Module.new { const_set(:Messaging, messaging) })
      mod.define_singleton_method(:_respond) { |*| nil }
      mod.warn_unset_stock_percent
      said
    end

    it 'warns for a kit with stock unset or 0' do
      expect(warnings(kit: true, stock: nil)).not_to be_empty
      expect(warnings(kit: true, stock: 0)).not_to be_empty
    end

    it 'is quiet for a kit with a stock percent, or for a plain sack' do
      expect(warnings(kit: true, stock: 50)).to be_empty
      expect(warnings(kit: false, stock: nil)).to be_empty
    end
  end

  describe 'Utility.assert_herbalist_reachable' do
    def assert(reachable:, close_after:)
      closed = []
      sack = Struct.new(:close_after).new(close_after)
      sack.define_singleton_method(:close) { closed << :close }
      mod = LicSource.module_with('eherbs.lic', :assert_herbalist_reachable, within: 'Utility')
      mod.define_singleton_method(:herbalist_reachable?) { reachable }
      mod.define_singleton_method(:_respond) { |*| nil }
      mod.define_singleton_method(:exit) { raise SystemExit }
      mod.const_set(:Msg, Module.new { define_singleton_method(:monsterbold) { |t| t } })
      mod.const_set(:EHerbs, eherbs_double({}, sack))
      begin
        mod.assert_herbalist_reachable
        [:returned, closed]
      rescue SystemExit
        [:exited, closed]
      end
    end

    it 'does nothing when a herbalist can be reached' do
      expect(assert(reachable: true, close_after: true)).to eq([:returned, []])
    end

    it 'exits, closing the sack only when eherbs opened it' do
      expect(assert(reachable: false, close_after: true)).to eq([:exited, [:close]])
      expect(assert(reachable: false, close_after: false)).to eq([:exited, []])
    end
  end

  # ;eherbs in <container> with buying on looks in the own herbsack before
  # the herbalist; what it takes from there goes back there.
  describe 'the own herbsack' do
    let(:herbsack) { EO::Herbs::Sack.new(Struct.new(:id, :name).new('20', 'leather herb satchel')) }
    let(:named) { EO::Herbs::Sack.new(Struct.new(:id, :name).new('30', 'wooden bench')) }

    def eherbs(data, in_use)
      mod = LicSource.module_with('eherbs.lic', :own_sack, :herbs_from, :stow_used)
      mod.class_variable_set(:@@data, data)
      mod.class_variable_set(:@@own_sack, nil)
      mod.define_singleton_method(:sack) { in_use }
      mod
    end

    before do
      satchel = herbsack
      allow(EO::Herbs::Sack).to receive(:find) { |name| name == 'satchel' ? satchel : raise(EO::Guild::Error, 'none') }
    end

    it 'is the herbsack while another container is in use' do
      expect(eherbs({ herb_container: 'satchel' }, named).own_sack).to equal(herbsack)
    end

    it 'is nothing when the herbsack is the one in use, none is set, or it cannot be found' do
      expect(eherbs({ herb_container: 'satchel' }, herbsack).own_sack).to be_nil
      expect(eherbs({ herb_container: '' }, named).own_sack).to be_nil
      expect(eherbs({ herb_container: 'gone' }, named).own_sack).to be_nil
    end

    it 'puts a herb taken from the herbsack back there, and the rest in the container in use' do
      leaf = Struct.new(:id).new('7')
      other = Struct.new(:id).new('8')
      mod = eherbs({ herb_container: 'satchel', used_herbs: %w[7 8], start_room: nil }, named)
      mod.herbs_from['7'] = herbsack
      stub_const('GameObj', Module.new do
        define_singleton_method(:right_hand) { leaf }
        define_singleton_method(:left_hand) { other }
      end)
      allow(herbsack).to receive(:put_back)
      allow(named).to receive(:put_back)
      mod.stow_used
      expect(herbsack).to have_received(:put_back).with(leaf)
      expect(named).to have_received(:put_back).with(other)
    end
  end

  # The chain of if/elsif on the command line near the end of the script.
  # Only each branch's test is evaluated, against a stand-in Script and the
  # script's own var_names hash literal; no branch body runs.
  describe 'command line dispatch' do
    def self.source = Prism.parse(File.read(File.expand_path('../../scripts/eherbs.lic', __dir__))).value

    def self.find(node, &test)
      return nil unless node
      return node if test.call(node)

      node.compact_child_nodes.each do |child|
        found = find(child, &test)
        return found if found
      end
      nil
    end

    def self.branches
      chain = find(source) { |n| n.is_a?(Prism::IfNode) && n.predicate.slice.start_with?('Script.current.vars[0] =~ /^-?-?help/') }
      list = []
      while chain.is_a?(Prism::IfNode)
        list << chain.predicate.slice
        chain = chain.subsequent
      end
      list
    end

    def self.var_names
      write = find(source) { |n| n.is_a?(Prism::CallNode) && n.name == :[]= && n.slice.start_with?('settings_hash[:var_names]') }
      eval(write.arguments.arguments.last.slice)
    end

    let(:branches) { self.class.branches }

    def reached(line)
      vars = [line, *line.split]
      names = self.class.var_names
      mod = Module.new
      mod.const_set(:Script, Module.new { define_singleton_method(:current) { Struct.new(:vars).new(vars) } })
      mod.const_set(:EHerbs, Module.new { define_singleton_method(:data) { { var_names: names } } })
      branches.find { |test| mod.module_eval(test) }
    end

    it 'finds the chain' do
      expect(branches.size).to eq(10)
    end

    {
      'help'                     => '/^-?-?help/',
      'debug'                    => '/debug/',
      'list'                     => '/^list$/',
      'settings'                 => '/^settings$/',
      'setup'                    => "== 'setup'",
      'set herbsack green pouch' => "== 'herbsack'",
      'set mending on'           => 'keys.include?',
      'set stock 50'             => "== 'stock'",
      'yaba=off'                 => '=(on|off',
      'load'                     => '/load/'
    }.each do |line, branch|
      it "sends #{line.inspect} to the #{branch} branch" do
        expect(reached(line)).to include(branch)
      end
    end

    # eherbs has had no debug lines since its work moved to the library.
    it 'has the debug branch say so and save nothing, and the help not offer it' do
      chain = self.class.find(self.class.source) { |n| n.is_a?(Prism::IfNode) && n.predicate.slice.end_with?('=~ /debug/') }
      expect(chain.statements.slice).to include('no debug lines').and include('exit')
      expect(chain.statements.slice).not_to include('save_setting')
      help = LicSource.methods('eherbs.lic', :print_help, within: 'Msg')[:print_help]
      expect(help).not_to include('debug')
    end

    it 'leaves the commands that do the work to the code after the chain' do
      expect(reached('stock herbs')).to be_nil
      expect(reached('blood')).to be_nil
    end
  end
end
