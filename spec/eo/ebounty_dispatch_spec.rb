# frozen_string_literal: true

require 'prism'
require_relative '../spec_helper'

# ebounty.lic cannot be loaded outside Lich, so this reads its top-level
# command dispatch from the source with Prism: the version check that exits
# first, then the `when` list of the case on Script.current.vars[1] (the
# first word). Only literal strings, regexps and nil are evaluated.
RSpec.describe 'ebounty command dispatch' do
  def self.literal(node)
    case node
    when Prism::StringNode, Prism::RegularExpressionNode then eval(node.slice)
    when Prism::NilNode then NilClass
    end
  end

  def self.branches
    path = File.expand_path('../../scripts/ebounty.lic', __dir__)
    found = []
    Prism.parse(File.read(path)).value.statements.body.each do |node|
      if node.is_a?(Prism::IfNode) && node.predicate.slice.start_with?('Script.current.vars[1] =~ ')
        found << ['version check', [literal(node.predicate.arguments.arguments.first)]]
      elsif node.is_a?(Prism::CaseNode) && node.predicate&.slice == 'Script.current.vars[1]'
        node.conditions.each do |w|
          found << [w.conditions.map { |c| c.slice[0, 40] }.join(', '), w.conditions.map { |c| literal(c) }]
        end
        found << ['else', [Object]]
      end
    end
    found
  end

  let(:branches) { self.class.branches }

  # Lich splits the command line into words; vars[1] is the first.
  def reached(line)
    word = line.split.first
    branches.find { |_label, tests| tests.any? { |t| t && t === word } }&.first
  end

  it 'finds the version check and the dispatcher' do
    expect(branches.first.first).to eq('version check')
    expect(branches.size).to be > 10
  end

  {
    ''                                             => 'nil, /once/, /basic/i',
    'once'                                         => 'nil, /once/, /basic/i',
    'basic'                                        => 'nil, /once/, /basic/i',
    'BASIC'                                        => 'nil, /once/, /basic/i',
    'setup'                                        => '/settings|setup/',
    'settings help'                                => '/settings|setup/',
    'settings skip_healing true'                   => '/settings|setup/',
    'settings bounty_types culling gem_collecting' => '/settings|setup/',
    'settings selling_script eloot'                => '/settings|setup/',
    'settings debug on'                            => '/settings|setup/',
    'settings forage_location "the version room"'  => '/settings|setup/',
    'remove'                                       => "'remove'",
    'forage'                                       => "'forage'",
    'forage bounty'                                => "'forage'",
    'forage acantha leaf 5 location'               => "'forage'",
    'load'                                         => "'load'",
    'list'                                         => "'list'",
    'location'                                     => '/location/i',
    'creature'                                     => '/creature/i',
    'bounty'                                       => '/bounty/i',
    'debug'                                        => "'debug'",
    'test'                                         => "'test'",
    'version'                                      => 'version check',
    'help'                                         => 'else'
  }.each do |line, branch|
    it "sends #{line.inspect} to #{branch}" do
      expect(reached(line)).to eq(branch)
    end
  end
end
