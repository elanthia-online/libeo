# frozen_string_literal: true

require 'date'
require 'fileutils'
require 'monitor'
require 'yaml'

module EO
  # The settings every e-script carries: whether Lich can open its window,
  # the profile file they are saved to, and every script's settings held for
  # the others to read. The rest is beside this file: settings/words.rb (the
  # command line), settings/table.rb (the settings table and its listing),
  # settings/window.rb (the setup window's shared parts).
  module Settings
    # @param form [Symbol] the Lich::WebUI form class the window is built on
    # @return [Boolean] whether Lich can open a WebUI window with that form
    def self.available?(form = :SettingsForm)
      webui_lich? && defined?(Lich::WebUI) && Lich::WebUI.respond_to?(:presentation_enabled?) &&
        Lich::WebUI.presentation_enabled? && Lich::WebUI.const_defined?(form, false) ? true : false
    end

    # Whether this is a Lich the setup windows are written for (WEBUI_LICH or
    # later, its betas included). Lich loads Lich::API.webui_page at boot from
    # 5.28.0, whether or not its windows are on; 5.26 and 5.27 carry an older
    # WebUI, which another script can load, so Lich::WebUI alone does not tell.
    #
    # @return [Boolean]
    def self.webui_lich?
      defined?(Lich::API) && Lich::API.respond_to?(:webui_page) ? true : false
    end

    # The Lich the setup windows are written for, which rolls out the WebUI.
    # Earlier ones carry an older WebUI, or none.
    WEBUI_LICH = '5.28.0'

    # Why Lich cannot open a setup window, for what a script tells the player.
    #
    # @param form [Symbol] the Lich::WebUI form class the window is built on
    # @return [Symbol, nil] :lich when this Lich is older than WEBUI_LICH or
    #   has not the form; :no_gui when it has both and its windows are off;
    #   nil when a window can open
    def self.missing_window(form = :SettingsForm)
      return nil if available?(form)

      webui_lich? && defined?(Lich::WebUI) && Lich::WebUI.const_defined?(form, false) ? :no_gui : :lich
    end

    # The character's profile file for a script: <data>/<game>/<character>/<script>.yaml.
    #
    # @param script [String] e.g. 'ebounty'
    # @param name [String] the character
    # @return [String]
    def self.profile_path(script, name: Char.name)
      File.join(DATA_DIR, XMLData.game, name, "#{script}.yaml")
    end

    # The e-scripts with a profile file, held in memory for any script to read.
    SCRIPTS = %w[ebounty echild ecleanse eherbs eloot escortgo2 ewaggle ewander].freeze

    # What libeo holds, by script: read from the files when libeo loads, and
    # replaced whenever the script loads or saves its own.
    @held ||= {}

    # One save at a time. Every script is a thread of the one Lich, and two
    # saving a profile together would write and rename the same temporary
    # file, so one of them ended on Errno::ENOENT.
    @saving ||= Monitor.new

    # Read every e-script's profile into memory. libeo.lic calls this when
    # it loads.
    #
    # @param scripts [Array<String>]
    # @return [void]
    def self.preload(scripts = SCRIPTS)
      scripts.each do |script|
        load_profile(script)
      rescue StandardError => e
        notify("could not read #{script}'s settings: #{e.class}: #{e.message}")
      end
    end

    # Another script's settings, as that script last loaded or saved them.
    # Frozen: only the script itself changes its settings, and its save
    # puts the new values here.
    #
    # @param script [String, Symbol] e.g. :eloot
    # @return [Hash, nil] nil when the script has no profile
    def self.read(script)
      script = script.to_s
      load_profile(script) unless @held.key?(script)
      @held[script]
    end

    # A script's settings kept in its profile and used like CharSettings:
    # read with [], and []= saves. A list changed in place is saved by
    # #save, and again when the script exits. For a script that kept its
    # settings in CharSettings.
    class Store
      # @param script [String]
      # @param migrate [Array<String>] keys copied from CharSettings when the
      #   script has no profile yet; CharSettings is left as it was
      def initialize(script, migrate: [])
        @script = script
        @values = Settings.load_profile(script) || migrate.to_h { |key| [key, Settings.plain(CharSettings[key])] }
        save unless File.exist?(Settings.profile_path(script))
      end

      # @param key [String]
      def [](key) = @values[key]

      # @param key [String]
      # @param value [Object]
      def []=(key, value)
        @values[key] = value
        save
      end

      # @return [String] the file written
      def save = Settings.save_profile(@script, @values)

      # @return [Hash]
      def to_h = @values
    end

    # The script's Store, saved again when the script exits.
    #
    # @param script [String]
    # @param migrate [Array<String>] see Store#initialize
    # @return [Store]
    def self.store(script, migrate: [])
      store = Store.new(script.to_s, migrate: migrate)
      before_dying { store.save }
      store
    end

    # Keep a frozen copy of a script's settings for the others to read.
    #
    # @api private
    # @param script [String]
    # @param settings [Hash, nil]
    # @return [void]
    def self.hold(script, settings)
      @held[script] = settings && deep_freeze(Marshal.load(Marshal.dump(settings)))
    end

    # A value with Lich's CharSettings proxies swapped for what they wrap,
    # at any depth: a proxy written to YAML cannot be read back.
    #
    # @api private
    def self.plain(value)
      value = value.target while value.class.name.to_s.end_with?('SettingsProxy') && value.respond_to?(:target)
      case value
      when Hash then value.to_h { |k, v| [plain(k), plain(v)] }
      when Array then value.map { |v| plain(v) }
      else value
      end
    end

    # Freeze a value and every hash and array inside it.
    #
    # @return [Object] value
    # @api private
    def self.deep_freeze(value)
      case value
      when Hash then value.each_value { |v| deep_freeze(v) }
      when Array then value.each { |v| deep_freeze(v) }
      end
      value.freeze
    end

    # @param script [String]
    # @param name [String] the character
    # @return [Hash, nil] the saved settings, nil when there is no profile yet
    def self.load_profile(script, name: Char.name)
      path = profile_path(script, name: name)
      settings = File.exist?(path) ? read_file(path) : nil
      # Lich's name for the character is empty until the login is done: no
      # profile found then is nobody's, and is not held as this character's
      hold(script, settings) if name == Char.name && !name.to_s.empty?
      settings
    end

    # What the settings may hold beyond YAML's plain values: what a script
    # can put in a profile and save, so it can be read back.
    PERMITTED = [Symbol, Date, Time, Range, Set].freeze

    # A profile's contents. A file that cannot be read (cut short, garbage,
    # not settings) is moved aside to <name>.bad with a warning that names
    # it, and reads as no profile, so the script starts on its defaults and
    # the player's old settings are kept in the .bad file. One set aside
    # earlier is left as it is: the next goes to .bad.2, and so on.
    #
    # @api private
    # @return [Hash, nil]
    def self.read_file(path)
      data = YAML.safe_load_file(path, permitted_classes: PERMITTED)
      return data if data.nil? || data.is_a?(Hash)

      set_aside(path, 'it does not hold settings')
    rescue Psych::Exception => e
      set_aside(path, e.message)
    end

    # @api private
    # @return [nil]
    def self.set_aside(path, why)
      bad = "#{path}.bad"
      taken = 1
      bad = "#{path}.bad.#{taken += 1}" while File.exist?(bad)
      begin
        File.rename(path, bad)
        notify("#{path} could not be read (#{why}); moved to #{bad}, starting on the defaults")
      rescue SystemCallError
        notify("#{path} could not be read (#{why}); starting on the defaults")
      end
      nil
    end

    # Warn the user, when Lich is there to show it.
    #
    # @param text [String]
    # @api private
    def self.notify(text)
      Lich::Messaging.msg('warn', "libeo: #{text}") if defined?(Lich::Messaging)
    end

    # Write a file through a temporary one, so a crash leaves the old file
    # whole. Windows refuses the rename while another handle has the target
    # open, so it is tried again for a moment.
    #
    # @api private
    def self.write_file(path, text)
      temp = "#{path}.#{Process.pid}.tmp"
      File.write(temp, text)
      tries = 0
      begin
        File.rename(temp, path)
      rescue Errno::EACCES
        tries += 1
        raise if tries >= 5

        sleep(0.05 * tries)
        retry
      end
    ensure
      File.delete(temp) if temp && File.exist?(temp)
    end

    # Write the settings, making the character's directory when it is new.
    #
    # @param script [String]
    # @param settings [Hash]
    # @return [String] the file written
    def self.save_profile(script, settings)
      path = profile_path(script)
      settings = plain(settings)
      @saving.synchronize do
        FileUtils.mkdir_p(File.dirname(path))
        write_file(path, settings.to_yaml)
        hold(script, settings)
      end
      path
    end

    # Change what a profile holds and save it, as one step: for a profile
    # more than one script writes, where a save of what was read a moment
    # ago would undo what another script saved since.
    #
    # @param script [String]
    # @yieldparam settings [Hash] what is saved now (frozen); {} with no profile
    # @yieldreturn [Hash] what to save
    # @return [String] the file written
    def self.update_profile(script)
      @saving.synchronize { save_profile(script.to_s, yield(read(script) || {})) }
    end
  end
end
