# frozen_string_literal: true

# libeo's version gate. A script calls EO.require right after
# Script.loadlib('libeo') with the libeo version it was written against.
#
# The files under scripts/eo/ are loaded by libeo.lic with `load`, so they
# run at the top level and `module EO` is ::EO, the same constant the engine
# library and scripts see. (A script body is evaluated inside Lich::Common,
# which is why libeo.lic itself never opens the module.)
module EO
  VERSION = '0.64.10'.freeze

  # The lowest version a caller may name that this library still serves. Raise it
  # when an API is removed, so a script built against the removed API fails at
  # load rather than at the call.
  OLDEST_SUPPORTED = '0.1.0'.freeze

  # Raised by EO.require when the library and the script do not match.
  class VersionError < StandardError; end

  # Too new a request means the script is ahead of the library the user has;
  # too old means the library dropped something the script may use. Both are loud.
  #
  # @param wanted [String] the version the calling script was built against
  # @return [true]
  # @raise [VersionError] on a mismatch, after telling the user how to fix it
  def self.require(wanted)
    have = Gem::Version.new(VERSION)
    want = Gem::Version.new(wanted.to_s)
    caller_name = defined?(Script) && Script.current&.name || 'script'
    if want > have
      Lich::Messaging.msg('error', "#{caller_name} needs libeo #{wanted} but #{VERSION} is installed. #{update_hint}")
      raise VersionError, "libeo #{VERSION} is older than #{wanted} required by #{caller_name}"
    elsif want < Gem::Version.new(OLDEST_SUPPORTED)
      Lich::Messaging.msg('error', "#{caller_name} was built against libeo #{wanted}, which #{VERSION} no longer supports. Update #{caller_name}.")
      raise VersionError, "libeo #{VERSION} no longer supports #{wanted} required by #{caller_name}"
    end
    true
  end

  # The Lich that first follows a gem's releases (;lich5-update --add-gem).
  GEM_PACKAGES_LICH = '5.25.0'.freeze

  # How to get a newer libeo, for the Lich that is running: its updater
  # where it has one for gems, the release page and the installer where it
  # has not.
  #
  # @return [String]
  def self.update_hint
    follows = defined?(LICH_VERSION) && Gem::Version.new(LICH_VERSION) >= Gem::Version.new(GEM_PACKAGES_LICH)
    if follows
      'Update it with ;lich5-update --update-gem=elanthia-online/libeo (if Lich says it is not registered, --add-gem=elanthia-online/libeo).'
    else
      'Update it from https://github.com/elanthia-online/libeo/releases: gem install the new libeo gem, then run: libeo install'
    end
  end

  # @return [String] the library version
  def self.version
    VERSION
  end
end
