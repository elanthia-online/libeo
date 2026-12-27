# frozen_string_literal: true

require 'tempfile'
require_relative 'spec_helper'
require_relative 'lic_calls'

# The Ruby in the docs is checked the way the scripts are: every EO constant
# it names is one the library has, and every call on one is a call the
# method would take.
RSpec.describe 'the code in the docs' do
  root = File.expand_path('..', __dir__)

  before(:all) do
    loader = File.read(File.join(root, 'scripts', 'libeo.lic'))
    loader[/^parts = %w\[(.*?)\]/m, 1].split.each { |part| require File.join(root, 'scripts', 'eo', part) }
  end

  Dir[File.join(root, 'docs', '*.md'), File.join(root, 'README.md')].each do |path|
    # a sketch leaves "..." where the reader's own code goes
    blocks = File.read(path).scan(/^```ruby\n(.*?)^```/m).flatten.map { |code| code.gsub('...', 'nil') }
    next if blocks.none? { |code| code.include?('EO') }

    it "#{File.basename(path)} names library constants and calls them as their methods take" do
      refused = blocks.flat_map do |code|
        file = Tempfile.new(['doc', '.rb'])
        file.write(code)
        file.close
        constants, calls = LicCalls.read(file.path)
        gone = constants.reject { |const, _| Object.const_defined?(const) }.map { |const, _| "#{const}: no such constant" }
        gone + calls.filter_map do |call|
          next unless Object.const_defined?(call.const)

          receiver = Object.const_get(call.const)
          method = if call.name == :new && receiver.is_a?(Class) then receiver.instance_method(:initialize)
                   elsif receiver.respond_to?(call.name) then receiver.method(call.name)
                   end
          why = method ? LicCalls.refusal(method, call) : 'no such method'
          "#{call.const}.#{call.name}: #{why}" if why
        end
      end
      expect(refused).to be_empty
    end
  end
end
