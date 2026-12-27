# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../lic_source'
require_relative '../../scripts/eo/settings'

# What ;eloot setup and ;ebounty setup say when Lich cannot open the window,
# read out of the scripts and run with libeo's own test of why.
RSpec.describe 'the no-setup-window notice' do
  let(:said) { [] }

  before do
    lines = said
    stub_const('ELoot', Module.new { define_singleton_method(:msg) { |text:, **| lines << text } })
    stub_const('EBounty', Module.new { define_singleton_method(:msg) { |_type, text| lines << text } })
    stub_const('Script', Module.new { define_singleton_method(:current) { Struct.new(:name).new('script') } })
  end

  # Lich as a release is: the WebUI's code and form there, its windows on or
  # off. 5.28.0 loads Lich::API.webui_page at boot; 5.26 and 5.27 do not.
  def lich(version, windows:)
    stub_const('LICH_VERSION', version)
    stub_const('Lich::WebUI', Module.new { define_singleton_method(:presentation_enabled?) { windows } })
    stub_const('Lich::WebUI::ListSettingsForm', Class.new)
    if Gem::Version.new(version) >= Gem::Version.new('5.28.0')
      stub_const('Lich::API', Module.new { define_singleton_method(:webui_page) { |**| nil } })
    else
      stub_const('Lich::API', Module.new)
    end
  end

  { 'eloot.lic' => 'ELoot', 'ebounty.lic' => 'EBounty' }.each do |script, within|
    describe script do
      let(:notice) { LicSource.module_with(script, :settings_cli_notice, within: within) }

      it 'says Lich 5.27.0 is too old, its windows on or off, not that it runs with --no-gui' do
        lich('5.27.0', windows: true)
        notice.settings_cli_notice
        expect(said.first).to include('needs Lich 5.28.0 or later')
        said.clear
        lich('5.27.0', windows: false)
        notice.settings_cli_notice
        expect(said.first).to include('needs Lich 5.28.0 or later')
        expect(said.join).not_to include('--no-gui')
        expect(said.join).to include('The command line still works')
      end

      it 'says --no-gui on Lich 5.28.0 with its windows off' do
        lich('5.28.0', windows: false)
        notice.settings_cli_notice
        expect(said.first).to include('--no-gui')
        expect(said.join).not_to include('Please update Lich')
      end
    end
  end

  %w[ewaggle.lic eherbs.lic ecleanse.lic].each do |script|
    it "#{script} asks the library whether the Lich is too old before it blames --no-gui" do
      code = File.read(File.expand_path("../../scripts/#{script}", __dir__))
      branch = code[/^ +if EO::Settings\.missing_window == :lich\n.*?\n +elsif !(?:\w+::)?Setup\.available\?\n.*?\n/m]
      expect(branch).not_to be_nil
      expect(branch.lines[1]).to include('needs Lich 5.28.0 or later')
      expect(branch.lines[3]).to include('--no-gui')
    end
  end
end
