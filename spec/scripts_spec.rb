# frozen_string_literal: true

require_relative 'spec_helper'
require_relative 'lic_calls'

# The scripts cannot run outside Lich, but what they ask of the library can
# be checked: every EO constant and method a script names is one the library
# has, each call is one the method would take (how many arguments, which
# keywords), and the version it requires is one this library satisfies and
# the one its header names. Not checked: that the version required is new
# enough for what the script calls; nothing records when a method arrived.
RSpec.describe 'the scripts' do
  root = File.expand_path('../scripts', __dir__)
  scripts = Dir[File.join(root, '*.lic')].reject { |path| File.basename(path) == 'libeo.lic' }

  before(:all) do
    loader = File.read(File.join(root, 'libeo.lic'))
    parts = loader[/^parts = %w\[(.*?)\]/m, 1].split
    parts.each { |part| require File.join(root, 'eo', part) }
  end

  scripts.each do |path|
    name = File.basename(path)
    # comments and the header are not calls
    code = File.read(path).gsub(/^=begin.*?^=end/m, '').gsub(/#[^{].*$/, '')

    describe name do
      it 'names only methods the library has' do
        missing = code.scan(/\b(EO(?:::[A-Z]\w*)*)\.([a-z_]\w*[?!]?)/).uniq.reject do |const, method|
          Object.const_get(const).respond_to?(method)
        rescue NameError
          false
        end
        expect(missing.map { |const, method| "#{const}.#{method}" }).to be_empty
      end

      it 'names only constants the library has' do
        constants, = LicCalls.read(path)
        gone = constants.reject { |const, _line| Object.const_defined?(const) }
        expect(gone.map { |const, line| "#{const} (line #{line})" }).to be_empty
      end

      it 'calls the library with arguments its methods take' do
        _, calls = LicCalls.read(path)
        expect(calls).not_to be_empty
        refused = calls.filter_map do |call|
          receiver = Object.const_get(call.const)
          method = if call.name == :new && receiver.is_a?(Class)
                     receiver.instance_method(:initialize)
                   elsif receiver.respond_to?(call.name)
                     receiver.method(call.name)
                   end
          why = method ? LicCalls.refusal(method, call) : 'no such method'
          "#{call.const}.#{call.name} (line #{call.line}): #{why}" if why
        rescue NameError
          "#{call.const}.#{call.name} (line #{call.line}): no such constant"
        end
        expect(refused).to be_empty
      end

      it 'requires a libeo version this library is' do
        wanted = code[/EO\.require\('([\d.]+)'\)/, 1]
        expect(wanted).not_to be_nil
        expect(Gem::Version.new(wanted)).to be <= Gem::Version.new(EO::VERSION)
      end

      it 'reloads libeo for the version it requires, not another' do
        guard = code[/Script\.run\('libeo'\) if .*? < Gem::Version\.new\('([\d.]+)'\)/, 1]
        expect(guard).to eq(code[/EO\.require\('([\d.]+)'\)/, 1])
      end

      it 'says in its header the libeo version it requires' do
        needs = File.read(path)[/Needs libeo ([\d.]+)/, 1]
        skip 'no "Needs libeo" line in the header' if needs.nil?
        expect(needs).to eq(code[/EO\.require\('([\d.]+)'\)/, 1])
      end

      it 'says how to add libeo when it is not installed, and leaves any other load failure alone' do
        gate = File.read(path)[/^begin\n  Script\.loadlib\('libeo'\)\n.*?^end\n/m]
        expect(gate).not_to be_nil
        said = []
        run = lambda do |error|
          host = Object.new
          host.define_singleton_method(:exit) { throw :exited, :exited }
          stub_const('Script', Module.new { define_singleton_method(:loadlib) { |_name| raise error } })
          stub_const('Lich::Messaging', Module.new { define_singleton_method(:msg) { |kind, text| said << [kind, text] } })
          catch(:exited) { host.instance_eval(gate) }
        end

        expect(run.call(LoadError.new('script library not found: libeo'))).to eq(:exited)
        expect(said.size).to eq(1)
        expect(said.first.first).to eq('error')
        expect(said.first.last).to include(name.delete_suffix('.lic')).and include(';lich5-update --add-gem=elanthia-online/libeo')
        expect { run.call(LoadError.new('cyclic script library dependency: libeo')) }.to raise_error(LoadError, /cyclic/)
        expect(said.size).to eq(1)
      end

      it 'names itself, and no misspelling of itself, in the commands it tells the player' do
        # the header and its changelog are not what the player is told
        said = code.scan(/;(e[a-z0-9]+)\b/).flatten.uniq
        expect(said - scripts.map { |script| File.basename(script, '.lic') }).to be_empty
      end

      it 'is listed in the README' do
        expect(File.read(File.join(root, '..', 'README.md'))).to include("- `scripts/#{name}`")
      end
    end
  end

  describe 'libeo.lic' do
    let(:text) { File.read(File.join(root, 'libeo.lic')) }

    it 'loads every file of the library itself, so a second run reads each one again' do
      parts = text[/^parts = %w\[(.*?)\]/m, 1].split
      files = Dir[File.join(root, 'eo', '**', '*.rb')].map { |file| file.delete_prefix("#{File.join(root, 'eo')}/").delete_suffix('.rb') }
      expect(files).not_to be_empty
      expect(files - parts).to be_empty
      expect(parts - files).to be_empty
      expect(parts.uniq).to eq(parts)
      expect(text).to match(/^  parts\.each \{ |part| load File\.join\(base, /)
    end

    it 'has the header version of the library' do
      expect(text[/^\s*version:\s*([\d.]+)/, 1]).to eq(EO::VERSION)
    end

    it 'is shown in the README as the scripts load it: the three lines, at the library version' do
      snippet = File.read(File.join(root, '..', 'README.md'))[/```ruby\n(.*?)```/m, 1]
      expect(snippet.lines.map(&:strip)).to eq(
        ["Script.loadlib('libeo')",
         "Script.run('libeo') if Gem::Version.new(::EO::VERSION) < Gem::Version.new('#{EO::VERSION}')",
         "EO.require('#{EO::VERSION}')"]
      )
    end

    it 'shows the library version in its loading example' do
      expect(text.scan(/Gem::Version\.new\('([\d.]+)'\)|EO\.require\('([\d.]+)'\)/).flatten.compact.uniq).to eq([EO::VERSION])
    end
  end
end
