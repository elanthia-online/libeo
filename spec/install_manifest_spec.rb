# frozen_string_literal: true

require 'open3'
require 'rbconfig'
require 'tmpdir'
require_relative 'spec_helper'
require_relative '../lib/libeo/install'

RSpec.describe LibEO::Install, 'with a manifest that cannot be read' do
  around do |example|
    Dir.mktmpdir('libeo-manifest') do |dir|
      @directory = dir
      example.run
    end
  end

  let(:lich_dir) do
    dir = File.join(@directory, 'Lich5')
    FileUtils.mkdir_p(File.join(dir, 'scripts'))
    FileUtils.mkdir_p(File.join(dir, 'lib'))
    File.write(File.join(dir, 'lich.rbw'), '')
    File.write(File.join(dir, 'lib', 'version.rb'), "LICH_VERSION = '5.22.0'\n")
    dir
  end
  let(:manifest_path) { File.join(lich_dir, 'scripts', described_class::MANIFEST) }

  def payload(version: '1.0.0', parts: %w[help.rb travel.rb])
    root = File.join(@directory, "payload-#{version}")
    FileUtils.mkdir_p(File.join(root, 'eo'))
    File.write(File.join(root, 'libeo.lic'), "=begin\n      required: Lich >= 5.22.0\n=end\n")
    File.write(File.join(root, 'eo', 'version.rb'), "  VERSION = '#{version}'.freeze\n")
    parts.each { |part| File.write(File.join(root, 'eo', part), "# #{part}\n") }
    root
  end

  def break_manifest(text)
    FileUtils.mkdir_p(File.dirname(manifest_path))
    File.write(manifest_path, text)
  end

  [['cut short', '{"version": "1.0'], ['empty', ''], ['no files', '{"version":"1"}'], ['files not a hash', '{"files":[]}']].each do |name, text|
    it "names the file instead of failing in the parser when the manifest is #{name}" do
      break_manifest(text)
      expect { described_class.manifest(lich_dir) }.to raise_error(described_class::Error, /#{Regexp.escape(manifest_path)}/)
      expect { described_class.uninstall(lich_dir) }.to raise_error(described_class::Error, /libeo install/)
      expect { described_class.check(lich_dir) }.to raise_error(described_class::Error, /libeo install/)
    end
  end

  it 'installs over it, saying so, and writes a manifest that reads' do
    break_manifest('{"version": "1.0')
    result = nil
    expect { result = described_class.install(lich_dir, root: payload) }.to output(/unreadable.*libeo install/).to_stderr
    expect(result[:copied]).to include('libeo.lic')
    expect(described_class.manifest(lich_dir)['files']).to include('libeo.lic')
  end

  it 'leaves no temporary manifest behind' do
    described_class.install(lich_dir, root: payload)
    expect(Dir.children(File.join(lich_dir, 'scripts'))).not_to include("#{described_class::MANIFEST}.tmp")
  end

  it 'keeps the old install and manifest when a copy fails, and removes stale files only after the copies' do
    described_class.install(lich_dir, root: payload(parts: %w[help.rb old.rb]))
    before = File.read(manifest_path)
    allow(FileUtils).to receive(:cp).and_raise(Errno::EACCES)
    expect { described_class.install(lich_dir, root: payload(version: '2.0.0', parts: %w[help.rb])) }.to raise_error(Errno::EACCES)
    expect(File.read(manifest_path)).to eq(before)
    expect(File.exist?(File.join(lich_dir, 'scripts', 'eo', 'old.rb'))).to be(true)
  end

  context 'when an upgrade fails partway' do
    let(:scripts) { File.join(lich_dir, 'scripts') }

    def tree = Dir.glob('**/*', File::FNM_DOTMATCH, base: scripts).select { |rel| File.file?(File.join(scripts, rel)) }.sort.to_h { |rel| [rel, File.read(File.join(scripts, rel))] }

    before { described_class.install(lich_dir, root: payload(parts: %w[help.rb old.rb])) }

    it 'changes nothing when the second copy fails' do
      before = tree
      copies = 0
      allow(FileUtils).to receive(:cp).and_wrap_original do |original, *args|
        copies += 1
        raise Errno::EACCES, args.last if copies == 2

        original.call(*args)
      end
      expect { described_class.install(lich_dir, root: payload(version: '2.0.0', parts: %w[help.rb new.rb])) }.to raise_error(Errno::EACCES)
      expect(tree).to eq(before)
      expect(described_class.check(lich_dir)).to eq(version: '1.0.0', missing: [], changed: [])
    end

    it 'puts back what it had replaced when a file cannot take its place' do
      before = tree
      renames = 0
      allow(File).to receive(:rename).and_wrap_original do |original, from, to|
        staged = from.end_with?(described_class::STAGED)
        renames += 1 if staged
        raise Errno::EACCES, to if staged && renames == 4

        original.call(from, to)
      end
      expect { described_class.install(lich_dir, root: payload(version: '2.0.0', parts: %w[help.rb new.rb])) }.to raise_error(Errno::EACCES)
      expect(tree).to eq(before)
      expect(described_class.check(lich_dir)).to eq(version: '1.0.0', missing: [], changed: [])
    end

    it 'leaves nothing of the staging behind after an upgrade that worked' do
      described_class.install(lich_dir, root: payload(version: '2.0.0', parts: %w[help.rb new.rb]))
      expect(tree.keys.grep(/libeo-(?:new|old)\z/)).to be_empty
      expect(tree.keys).to include('eo/new.rb')
      expect(tree.keys).not_to include('eo/old.rb')
      expect(described_class.check(lich_dir)).to eq(version: '2.0.0', missing: [], changed: [])
    end
  end

  describe 'the command' do
    def run(*args)
      exe = File.expand_path('../exe/libeo', __dir__)
      Open3.capture3(RbConfig.ruby, exe, '--lich-dir', lich_dir, *args)
    end

    it 'says what is wrong in a line, and exits 1, without a backtrace' do
      break_manifest('{"version": "1.0')
      _out, err, status = run('uninstall')
      expect(status.exitstatus).to eq(1)
      expect(err).to include('libeo: ').and include(manifest_path)
      expect(err).not_to include('.rb:')
    end

    it 'has doctor exit 0 for a whole install, and 1, naming the files, when some are gone' do
      described_class.install(lich_dir, root: described_class.payload_root)
      out, _err, status = run('doctor')
      expect(status.exitstatus).to eq(0)
      expect(out).not_to include('missing')

      File.delete(File.join(lich_dir, 'scripts', 'eo', 'version.rb'))
      File.write(File.join(lich_dir, 'scripts', 'eo', 'command.rb'), "# edited\n")
      out, _err, status = run('doctor')
      expect(status.exitstatus).to eq(1)
      expect(out).to include('missing: eo/version.rb').and include('changed since install: eo/command.rb').and include('libeo install')
    end

    it 'has doctor exit 0 for files only changed, and for no install at all' do
      _out, _err, status = run('doctor')
      expect(status.exitstatus).to eq(0)
      described_class.install(lich_dir, root: described_class.payload_root)
      File.write(File.join(lich_dir, 'scripts', 'eo', 'command.rb'), "# edited\n")
      out, _err, status = run('doctor')
      expect(status.exitstatus).to eq(0)
      expect(out).to include('changed since install: eo/command.rb')
    end

    it 'says a file it cannot put in place in a line, not a backtrace' do
      described_class.install(lich_dir, root: described_class.payload_root)
      # a directory where a file belongs, with something in it: nothing can take its place
      target = File.join(lich_dir, 'scripts', 'eo', 'version.rb')
      File.delete(target)
      FileUtils.mkdir_p(File.join(target, 'kept'))
      _out, err, status = run('install')
      expect(status.exitstatus).to eq(1)
      expect(err).to match(/\Alibeo: .*(denied|permission|directory)/i)
      expect(err.lines.size).to eq(1)
      expect(File.read(File.join(lich_dir, 'scripts', 'libeo.lic'))).to eq(File.read(File.join(described_class.payload_root, 'libeo.lic')))
    end
  end
end
