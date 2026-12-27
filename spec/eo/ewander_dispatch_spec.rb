# frozen_string_literal: true

require 'prism'
require_relative '../spec_helper'

# ewander.lic cannot be loaded outside Lich, so this reads the `when` list of
# EWander::CLI.run (a case on the first word, script.vars[1]) from the source
# with Prism and asks which branch each command line reaches. Only literal
# regexps and nil are evaluated; anything else falls to the else, which
# wanders for the words as creature names.
RSpec.describe 'ewander command dispatch' do
  def self.literal(node)
    case node
    when Prism::StringNode, Prism::RegularExpressionNode then eval(node.slice)
    when Prism::NilNode then NilClass
    end
  end

  def self.branches
    path = File.expand_path('../../scripts/ewander.lic', __dir__)
    found = nil
    walk = lambda do |node|
      next unless node

      found ||= node if node.is_a?(Prism::CaseNode) && node.predicate&.slice == 'cmd'
      node.compact_child_nodes.each { |child| walk.call(child) }
    end
    walk.call(Prism.parse(File.read(path)).value)
    found.conditions.map do |w|
      [w.statements.slice, w.conditions.map { |c| literal(c) }]
    end + [[found.else_clause.statements.slice, [Object]]]
  end

  let(:branches) { self.class.branches }

  def reached(line)
    word = line.split.first
    branches.find { |_label, tests| tests.any? { |t| t && t === word } }&.first
  end

  it 'finds the dispatcher' do
    expect(branches.size).to eq(7)
  end

  {
    ''                  => 'wander(args.drop(1))',
    'help'              => 'show_help',
    'HELP'              => 'show_help',
    'add'               => 'add_boundary(script)',
    'add 1234 5678'     => 'add_boundary(script)',
    'set 1234'          => 'add_boundary(script)',
    'rem'               => 'remove_boundary(script)',
    'rem 1234'          => 'remove_boundary(script)',
    'remove 1234'       => 'remove_boundary(script)',
    'del 1234'          => 'remove_boundary(script)',
    'delete 1234'       => 'remove_boundary(script)',
    'delay 1.5'         => 'set_delay(script)',
    'list'              => 'show_list',
    'clear'             => 'clear_all',
    # creature names that start with or contain a command word
    'adder'             => 'wander(args.drop(1))',
    'delver'            => 'wander(args.drop(1))',
    'remnant'           => 'wander(args.drop(1))',
    'troll list'        => 'wander(args.drop(1))',
    'kobold clear help' => 'wander(args.drop(1))',
    'helper'            => 'wander(args.drop(1))',
    '--compass'         => 'wander(args.drop(1))',
    '--compass kobold'  => 'wander(args.drop(1))'
  }.each do |line, branch|
    it "sends #{line.inspect} to #{branch}" do
      expect(reached(line)).to eq(branch)
    end
  end
end

RSpec.describe 'ewander CLI.wander' do
  require_relative '../lic_source'

  let(:calls) { [] }

  def run(*words)
    log = calls
    mod = LicSource.module_with('ewander.lic', :wander, within: 'CLI')
    mod.send(:module_function, :wander) # CLI is module_function
    mod.const_set(:Movement, Module.new { define_singleton_method(:clear_stuck) { log << :clear_stuck } })
    mod.const_set(:Loops, Module.new do
      define_singleton_method(:wander_any_target) { |compass:| log << [:any, compass] }
      define_singleton_method(:wander_named_targets) { |names, compass:| log << [:named, names, compass] }
    end)
    mod.wander(words)
    calls
  end

  it 'wanders for any target, by compass moves only with --compass' do
    expect(run).to eq([:clear_stuck, [:any, false]])
    calls.clear
    expect(run('--compass')).to eq([:clear_stuck, [:any, true]])
  end

  it 'takes --compass anywhere among the names, in any case, and not as a name' do
    expect(run('kobold', '--COMPASS', 'troll')).to eq([:clear_stuck, [:named, %w[kobold troll], true]])
    calls.clear
    expect(run('kobold')).to eq([:clear_stuck, [:named, %w[kobold], false]])
  end
end
