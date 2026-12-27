# frozen_string_literal: true

require 'digest'
require 'fileutils'
require 'json'

# The libeo gem's installer: copies the library the gem carries into a
# Lich install, and takes it out again. Ordinary Ruby, never loaded by
# Lich; `exe/libeo` is its command line.
module LibEO
  # Install, upgrade, uninstall and report on libeo in a Lich directory.
  #
  # What it copies is the gem's `scripts/` tree: `libeo.lic` and `eo/`.
  # What it installed is recorded in a manifest beside the parts, so an
  # upgrade removes a file a newer version dropped and an uninstall removes
  # exactly what was put there. Player data under `data/` is never touched.
  module Install
    # The paths under `scripts/` that make up an install.
    PAYLOAD = %w[libeo.lic eo].freeze

    # Where the manifest is kept, relative to Lich's `scripts/`.
    MANIFEST = File.join('eo', '.install-manifest.json')

    # Directory names a Lich install usually has, for #candidates.
    LICH_NAMES = %w[Lich5 lich5 Lich lich].freeze

    # Raised for anything the command line should report and stop on.
    class Error < StandardError; end

    module_function

    # @return [String] the `scripts/` directory this gem carries
    def payload_root = File.expand_path('../../scripts', __dir__)

    # Every file of the install, relative to `scripts/`.
    #
    # @param root [String] a `scripts/` directory
    # @return [Array<String>] relative paths, '/'-separated, sorted
    def payload_files(root = payload_root)
      PAYLOAD.flat_map do |entry|
        path = File.join(root, entry)
        next [entry] if File.file?(path)

        Dir.glob('**/*', base: path).select { |rel| File.file?(File.join(path, rel)) }.map { |rel| "#{entry}/#{rel}" }
      end.sort
    end

    # @param root [String] a `scripts/` directory
    # @return [String] the library version it carries, from EO::VERSION
    def version(root = payload_root)
      source = File.read(File.join(root, 'eo', 'version.rb'))
      source[/VERSION\s*=\s*'([^']+)'/, 1] or raise Error, 'cannot read EO::VERSION'
    end

    # @param root [String] a `scripts/` directory
    # @return [String] the Lich version libeo.lic's header requires
    def required_lich(root = payload_root)
      header = File.read(File.join(root, 'libeo.lic'))
      header[/required:\s*Lich\s*>=\s*([\d.]+)/, 1] or raise Error, 'cannot read the required Lich version'
    end

    # @param dir [String] a candidate Lich directory
    # @return [Boolean] whether it looks like a Lich install
    def lich?(dir)
      File.file?(File.join(dir, 'lich.rbw')) && File.directory?(File.join(dir, 'scripts'))
    end

    # Whether Lich itself is running this, for that directory: its updater
    # loads this file and calls .install(LICH_DIR).
    #
    # @param dir [String] a Lich directory
    # @return [Boolean]
    def running_in?(dir)
      defined?(::LICH_DIR) && defined?(::SCRIPT_DIR) && File.expand_path(::LICH_DIR) == File.expand_path(dir) ? true : false
    end

    # Where a Lich directory keeps its scripts. A running Lich says so
    # itself: started with --scripts=, it reads them from there and not from
    # scripts/ under its own directory.
    #
    # @param dir [String] a Lich directory
    # @return [String]
    def scripts_dir(dir)
      running_in?(dir) ? File.expand_path(::SCRIPT_DIR) : File.join(dir, 'scripts')
    end

    # Whether libeo can be installed for a Lich directory: it is a Lich
    # install, or it is the running Lich's own (which need not hold lich.rbw:
    # --home= names a directory apart from the program) and its scripts
    # directory is there.
    #
    # @param dir [String] a Lich directory
    # @return [Boolean]
    def installable?(dir)
      running_in?(dir) ? File.directory?(scripts_dir(dir)) : lich?(dir)
    end

    # @param dir [String] a Lich directory
    # @return [String, nil] its LICH_VERSION, or nil when it cannot be read
    def lich_version(dir)
      path = File.join(dir, 'lib', 'version.rb')
      File.file?(path) ? File.read(path)[/LICH_VERSION\s*=\s*'([^']+)'/, 1] : nil
    end

    # @param dir [String] a Lich directory
    # @param root [String] a `scripts/` directory
    # @return [Boolean, nil] whether its Lich is new enough; nil when unknown
    def lich_supported?(dir, root = payload_root)
      found = lich_version(dir)
      found && Gem::Version.new(found) >= Gem::Version.new(required_lich(root))
    end

    # Places a Lich install is usually found, in the order they are tried.
    #
    # @param home [String] the user's home directory
    # @param drives [Array<String>] drive roots to look under (Windows)
    # @return [Array<String>]
    def candidates(home: Dir.home, drives: windows_drives)
      roots = [home, File.join(home, 'Documents'), File.join(home, 'Desktop')] + drives
      roots.product(LICH_NAMES).map { |(root, name)| File.join(root, name) }.uniq
    end

    # @return [Array<String>] the drive roots that exist, C: to Z:, on Windows
    def windows_drives
      return [] unless Gem.win_platform?

      ('C'..'Z').map { |letter| "#{letter}:/" }.select { |root| File.directory?(root) }
    end

    # The Lich directory to install into.
    #
    # @param explicit [String, nil] --lich-dir, which must be a Lich install
    # @param env [String, nil] LICH_DIR, likewise
    # @param candidates [Array<String>] places to look otherwise
    # @return [String] the directory
    # @raise [Error] when none is found, or several are and none was named
    def find_lich(explicit: nil, env: ENV.fetch('LICH_DIR', nil), candidates: self.candidates)
      [[explicit, '--lich-dir'], [env, 'LICH_DIR']].each do |(dir, source)|
        next if dir.nil? || dir.empty?
        raise Error, "#{source} #{dir} is not a Lich install (no lich.rbw and scripts/)" unless lich?(dir)

        return File.expand_path(dir)
      end
      found = candidates.select { |dir| lich?(dir) }.map { |dir| File.expand_path(dir) }.uniq
      return found.first if found.size == 1
      raise Error, 'no Lich install found; name it with --lich-dir <path>' if found.empty?

      raise Error, "several Lich installs found (#{found.join(', ')}); name one with --lich-dir <path>"
    end

    # @param lich_dir [String] a Lich directory
    # @return [Hash, nil] the manifest of what is installed there, nil when
    #   there is none
    # @raise [Error] when the file is cut short or is not a manifest
    def manifest(lich_dir)
      path = File.join(scripts_dir(lich_dir), MANIFEST)
      return nil unless File.file?(path)

      record = JSON.parse(File.read(path))
      return record if record.is_a?(Hash) && record['files'].is_a?(Hash)

      raise Error, "#{path} is incomplete; libeo install writes it again"
    rescue JSON::ParserError
      raise Error, "#{path} is unreadable; libeo install writes it again"
    end

    # Copy the gem's scripts into Lich, replacing an earlier install.
    #
    # @param lich_dir [String] a Lich directory
    # @param root [String] a `scripts/` directory to install from
    # @return [Hash] :version, :copied and :removed (relative paths)
    def install(lich_dir, root: payload_root)
      raise Error, "#{lich_dir} is not a Lich install" unless installable?(lich_dir)

      scripts = scripts_dir(lich_dir)
      files = payload_files(root)
      stale = (recorded_files(lich_dir) || []) - files
      replace(scripts, root, files)
      digests = files.to_h { |rel| [rel, Digest::SHA256.file(File.join(scripts, rel)).hexdigest] }
      # only once every file is in place: an install that fails leaves the
      # old one, and its manifest, as they were
      stale.each { |rel| FileUtils.rm_f(File.join(scripts, rel)) }
      prune(scripts, stale)
      record = { 'version' => version(root), 'files' => digests }
      write_manifest(File.join(scripts, MANIFEST), JSON.pretty_generate(record))
      { version: record['version'], copied: files, removed: stale }
    end

    # What a file being put in place is called until it is, and what the file
    # it replaces is called until every one is.
    STAGED = '.libeo-new'
    REPLACED = '.libeo-old'

    # Put every file of the payload in place, or none. Each is copied beside
    # its target first, so a copy that fails has changed nothing; then each
    # takes its target's place, the old file kept beside it until all have,
    # so a replacement that fails is undone. A library with files of two
    # versions does not load.
    #
    # @api private
    # @param scripts [String] Lich's scripts directory
    # @param root [String] a `scripts/` directory to install from
    # @param files [Array<String>] relative paths
    # @return [void]
    def replace(scripts, root, files)
      targets = files.map { |rel| File.join(scripts, rel) }
      files.zip(targets) do |rel, target|
        FileUtils.mkdir_p(File.dirname(target))
        FileUtils.cp(File.join(root, rel), target + STAGED)
      end
      done = []
      begin
        targets.each do |target|
          File.rename(target, target + REPLACED) if File.file?(target)
          done << target
          File.rename(target + STAGED, target)
        end
      rescue SystemCallError
        done.reverse_each { |target| restore(target) }
        raise
      end
    ensure
      targets&.each { |target| FileUtils.rm_f([target + STAGED, target + REPLACED]) }
    end

    # Give a target its old file back, or take away a new one that had no
    # file before it. One that cannot be restored is left for the others.
    #
    # @api private
    def restore(target)
      if File.file?(target + REPLACED)
        File.rename(target + REPLACED, target)
      else
        FileUtils.rm_f(target)
      end
    rescue SystemCallError => e
      warn "warning: could not restore #{target}: #{e.message}"
    end

    # The files an earlier install recorded. A manifest that cannot be read
    # is no record: install writes it again, saying so.
    #
    # @api private
    # @return [Array<String>, nil]
    def recorded_files(lich_dir)
      manifest(lich_dir)&.fetch('files')&.keys
    rescue Error => e
      warn "warning: #{e.message}"
      nil
    end

    # Write the manifest through a temporary file, so a crash leaves the old
    # one whole.
    #
    # @api private
    def write_manifest(path, text)
      temp = "#{path}.tmp"
      File.write(temp, text)
      File.rename(temp, path)
    ensure
      FileUtils.rm_f(temp) if temp
    end

    # Remove exactly what the manifest says was installed.
    #
    # @param lich_dir [String] a Lich directory
    # @return [Array<String>] the relative paths removed
    # @raise [Error] when nothing was installed by this gem
    def uninstall(lich_dir)
      record = manifest(lich_dir) or raise Error, "no libeo install recorded in #{lich_dir}"
      scripts = scripts_dir(lich_dir)
      files = record.fetch('files').keys
      files.each { |rel| FileUtils.rm_f(File.join(scripts, rel)) }
      FileUtils.rm_f(File.join(scripts, MANIFEST))
      prune(scripts, files)
      files
    end

    # What is installed, and whether the files are still as installed.
    #
    # @param lich_dir [String] a Lich directory
    # @return [Hash, nil] :version, :missing and :changed (relative paths), or
    #   nil when nothing is recorded
    def check(lich_dir)
      record = manifest(lich_dir) or return nil
      scripts = scripts_dir(lich_dir)
      missing, present = record.fetch('files').partition { |(rel, _)| !File.file?(File.join(scripts, rel)) }
      changed = present.reject { |(rel, digest)| Digest::SHA256.file(File.join(scripts, rel)).hexdigest == digest }
      { version: record['version'], missing: missing.map(&:first), changed: changed.map(&:first) }
    end

    # Remove directories the install left empty, deepest first. Only
    # directories that held an installed file are considered.
    def prune(scripts, rels)
      dirs = rels.flat_map do |rel|
        parts = File.dirname(rel).split('/')
        (1..parts.size).map { |n| parts.first(n).join('/') }
      end
      dirs.uniq.reject { |dir| dir == '.' }.sort_by { |dir| -dir.count('/') }.each do |dir|
        path = File.join(scripts, dir)
        Dir.rmdir(path) if File.directory?(path) && Dir.empty?(path)
      end
    end
  end
end
