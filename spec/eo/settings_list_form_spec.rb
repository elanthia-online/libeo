# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/settings'
require_relative '../../scripts/eo/settings/window'

# EO::Settings.list_form: the ListSettingsForm subclass that clears a table's
# selection after Add or Delete, against a stand-in for Lich's form.
RSpec.describe EO::Settings, '.list_form' do
  let(:webui_error) { Class.new(StandardError) }
  let(:sets) { [] }

  # A form with the two private methods list_form wraps, or without them.
  def base_form(with_hooks: true)
    Class.new do
      attr_accessor :page

      def initialize(lists) = (@lists = lists)

      if with_hooks

        private

        def render_field(_tree, field, _refs, **) = Struct.new(:cid).new("cid-#{field[:key]}")
        def change_list(_key, _action, _event) = :changed
      end
    end
  end

  def page(raising: false)
    log = sets
    error = webui_error
    Object.new.tap do |p|
      p.define_singleton_method(:set) do |*args, **kw|
        raise error, 'closed' if raising

        log << [args, kw]
      end
    end
  end

  def form_for(base, page)
    stub_const('Lich::WebUI', Module.new)
    stub_const('Lich::WebUI::ListSettingsForm', base)
    stub_const('Lich::WebUI::Error', webui_error)
    EO::Settings.instance_variable_set(:@list_forms, nil)
    form = described_class.list_form.new({ names: [] })
    form.page = page
    form.instance_variable_set(:@page, page)
    form.send(:render_field, nil, { key: :names }, {})
    form
  end

  let(:event) { Struct.new(:viewer_id).new('v1') }

  it "clears that viewer's selection after a list change" do
    form = form_for(base_form, page)
    expect(form.send(:change_list, :names, :add, event)).to eq(:changed)
    expect(sets).to eq([[['cid-names', :selected, []], { viewer: 'v1' }]])
  end

  it 'ignores a window that closed before the selection was cleared' do
    form = form_for(base_form, page(raising: true))
    expect(form.send(:change_list, :names, :delete, event)).to eq(:changed)
  end

  it 'clears nothing for a field that is not a list' do
    form = form_for(base_form, page)
    form.send(:render_field, nil, { key: :tip }, {})
    form.send(:change_list, :tip, :add, event)
    expect(sets).to be_empty
  end

  it 'uses the form as Lich ships it when the methods it wraps are not there' do
    base = base_form(with_hooks: false)
    stub_const('Lich::WebUI', Module.new)
    stub_const('Lich::WebUI::ListSettingsForm', base)
    expect(described_class.list_form).to be(base)
  end
end
