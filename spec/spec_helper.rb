# frozen_string_literal: true

# COVERAGE=1 measures the library files. The scripts are not counted: their
# methods are read out with Prism and evaluated, which coverage cannot see.
if ENV['COVERAGE']
  require 'simplecov'
  SimpleCov.start do
    enable_coverage :branch
    root File.expand_path('..', __dir__)
    track_files 'scripts/eo/**/*.rb'
    add_filter %r{\A/spec/}
    add_group 'inventory', 'scripts/eo/inventory'
    add_group 'loot', 'scripts/eo/loot'
    add_group 'town', 'scripts/eo/town'
    add_group 'travel', 'scripts/eo/travel'
    add_group 'herbs', 'scripts/eo/herbs'
    add_group 'guild', 'scripts/eo/guild'
    add_group 'cleanse', 'scripts/eo/cleanse'
    add_group 'coordination', 'scripts/eo/coordination'
  end
end

require 'rspec'
require 'timeout'

# An example that never ends. Not a StandardError, so that no rescue in the
# code under test takes it for one of its own.
class SpecHung < Exception; end # rubocop:disable Lint/InheritException

# Seconds an example may take. The slowest takes under two; a loop that a
# change has left without an end fails here instead of stopping the suite.
SPEC_HANG_SECONDS = 30

RSpec.configure do |config|
  config.around do |example|
    Timeout.timeout(SPEC_HANG_SECONDS, SpecHung, "still running after #{SPEC_HANG_SECONDS} seconds") { example.run }
  end
  config.expect_with(:rspec) { |c| c.syntax = :expect }
  config.order = :random
  Kernel.srand config.seed
end
