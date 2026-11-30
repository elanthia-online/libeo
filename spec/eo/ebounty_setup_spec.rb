# frozen_string_literal: true

require_relative '../spec_helper'
require_relative '../lic_source'

# ebounty's setup window: "Get new bounty before quitting" must carry a change
# handler, or the window never tracks the box and clearing it when "Run one
# bounty and quit" is turned off does not reach Save.
RSpec.describe 'ebounty Setup#render_general' do
  let(:checks) { {} }

  def render
    seen = checks
    klass = Class.new do
      const_set(:BOUNTY_TYPES, [])
      define_method(:live) { { once_and_done: true } }
      define_method(:render_check) { |_ui, key, _label, **opts| seen[key] = opts }
      # Every other helper render_general calls draws something this spec does not check.
      define_method(:method_missing) { |*, **| nil }
      define_method(:respond_to_missing?) { |*| true }
    end
    LicSource.methods('ebounty.lic', :render_general, within: 'EBounty').each_value { |src| klass.class_eval(src) }
    stub_const('Stats', Struct.new(:prof).new('Warrior'))
    ui = Object.new
    def ui.method_missing(*, **) = (yield if block_given?)
    def ui.respond_to_missing?(*) = true
    klass.new.render_general(ui)
  end

  it 'binds Get new bounty before quitting' do
    render
    expect(checks.fetch(:new_bounty_on_exit)[:on]).to include(:change)
    expect(checks[:new_bounty_on_exit][:on][:change]).to respond_to(:call)
  end
end
