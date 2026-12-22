# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'fastererer/mcp/server'

describe Fastererer::CLI do
  include FileHelper

  include_context 'isolated environment'

  describe '.execute' do
    include_context 'with no shipped speedup held back'

    before { stub_const('ARGV', argv) }

    let(:argv) { [] }
    let(:config_name) { Fastererer::Config::FILE_NAME }

    context 'when a scanned file has an offense' do
      before { create_file('user.rb', '[].shuffle.first') }

      it 'exits 1 so the shell sees a failing status', :aggregate_failures do
        expect do
          described_class.execute
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
      end
    end

    context 'when no scanned file has an offense' do
      before { create_file('user.rb', '[].sample') }

      it 'returns without aborting' do
        expect { described_class.execute }.not_to raise_error
      end
    end

    context 'when the given path does not exist' do
      let(:argv) { ['no_such_path'] }

      it 'warns on stderr and exits 2 to distinguish a usage error', :aggregate_failures do
        expect { described_class.execute }
          .to output(/No such file or directory/).to_stderr
          .and raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
      end
    end

    context 'when given an unknown flag' do
      let(:argv) { ['--nope'] }

      it 'warns on stderr and exits 2 rather than dumping a backtrace', :aggregate_failures do
        expect { described_class.execute }
          .to output(/invalid option: --nope/).to_stderr
          .and raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
      end
    end

    context 'when given --mcp' do
      let(:argv) { ['--mcp'] }

      before { allow(Fastererer::MCP::Server).to receive(:start) }

      it 'starts the MCP server instead of scanning', :aggregate_failures do
        expect { described_class.execute }.not_to output.to_stdout
        expect(Fastererer::MCP::Server).to have_received(:start)
      end
    end

    [%w[--mcp app], %w[--mcp --format json]].each do |arguments|
      context "when given #{arguments.join(' ')}" do
        let(:argv) { arguments }

        before { allow(Fastererer::MCP::Server).to receive(:start) }

        it 'refuses the combination and exits 2', :aggregate_failures do
          expect { described_class.execute }
            .to output(/--mcp takes no path or --format/).to_stderr
            .and raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
        end
      end
    end

    context 'with a path argument that is not valid UTF-8' do
      let(:argv) { ["a\xFF.rb"] }

      it 'reports the path as missing and exits 2', :aggregate_failures do
        expect { described_class.execute }
          .to output("No such file or directory - a\uFFFD.rb\n").to_stderr
          .and raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
      end
    end

    context 'when an unknown flag holds unprintable text' do
      let(:argv) { ["--a\e\nb"] }

      it 'prints the text escaped on a single line', :aggregate_failures do
        expect do
          described_class.execute
        end.to output("invalid option: --a\\x1B\\x0Ab\n").to_stderr.and raise_error(SystemExit)
      end
    end

    context 'when an unknown flag resembles a known one' do
      let(:argv) { ['--formt'] }

      it 'keeps the suggestion on its own line', :aggregate_failures do
        expect { described_class.execute }
          .to output(/^invalid option: --formt\nDid you mean\?  format$/).to_stderr
          .and raise_error(SystemExit)
      end
    end

    context 'with a path argument' do
      let(:argv) { ['nested'] }

      before { create_file('nested/user.rb', '[].sample') }

      it 'scans the path it was given' do
        allow(Fastererer::FileTraverser).to receive(:new).and_call_original
        described_class.execute
        expect(Fastererer::FileTraverser).to have_received(:new).with('nested', formatter: anything)
      end
    end

    context 'with --no-color' do
      let(:argv) { ['--no-color'] }

      before { allow(Fastererer::Painter).to receive(:disable!) }

      it 'disables the painter' do
        described_class.execute
        expect(Fastererer::Painter).to have_received(:disable!)
      end
    end

    context 'without --no-color' do
      before { allow(Fastererer::Painter).to receive(:disable!) }

      it 'leaves the painter to decide for itself' do
        described_class.execute
        expect(Fastererer::Painter).not_to have_received(:disable!)
      end
    end

    context 'with --format text named explicitly' do
      let(:argv) { ['--format=text'] }
      let(:out) { StringIO.new }

      before do
        Fastererer::Painter.disable!
        create_file('user.rb', '[].shuffle.first')
      end

      after { Fastererer::Painter.enable! }

      it 'renders the human-readable report', :aggregate_failures do
        expect { described_class.execute(out: out) }.to raise_error(SystemExit)
        expect(out.string).to include('user.rb:1: W: Performance/ShuffleFirstVsSample')
      end
    end

    context 'with --format json' do
      let(:argv) { ['--format', 'json'] }
      let(:out) { StringIO.new }

      before { create_file('user.rb', '[].shuffle.first') }

      it 'writes the real scan to the injected stream', :aggregate_failures do
        expect { described_class.execute(out: out) }.to raise_error(SystemExit)
        shuffle_offense = hash_including('path' => 'user.rb', 'line' => 1,
                                         'rule' => 'Performance/ShuffleFirstVsSample')
        expect(JSON.parse(out.string)['offenses']).to contain_exactly(shuffle_offense)
      end
    end

    context 'with an unknown format' do
      let(:argv) { ['--format', 'bogus'] }
      let(:err) { StringIO.new }

      it 'names the format on the error stream and exits', :aggregate_failures do
        expect { described_class.execute(err: err) }.to raise_error(SystemExit)
        expect(err.string).to include('Unknown format')
      end
    end

    Fastererer::Formatters::FORMATS.each_key do |format|
      context "with a config that cannot be loaded and --format #{format}" do
        let(:argv) { ['--format', format] }
        let(:out) { StringIO.new }
        let(:err) { StringIO.new }

        before do
          create_file('user.rb', '[].shuffle.first')
          create_file('.fastererer.yml', 'speedups: [')
        end

        it 'prints only one line, on stderr, and exits 2', :aggregate_failures do
          expect do
            described_class.execute(out: out, err: err)
          end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
          expect(out.string).to be_empty
          expect(err.string).to match(/\ACannot load .+\.fastererer\.yml: .+\n\z/)
        end
      end
    end

    context 'with unprintable text in a config problem and its path' do
      let(:err) { StringIO.new }

      before do
        create_file("line\nbreak/.fastererer.yml", 'speedups: !ruby/object:A%1BB {}')
        create_file("line\nbreak/user.rb", '[].sample')
      end

      it 'prints the text escaped on a single line', :aggregate_failures do
        Dir.chdir("line\nbreak") do
          expect { described_class.execute(err: err) }.to raise_error(SystemExit)
        end
        expect(err.string).to include('line\x0Abreak').and end_with("A\\x1BB\n")
        expect(err.string.chomp).not_to match(/[[:cntrl:]]/)
      end
    end

    context 'with unprintable text in an unknown speedup' do
      let(:err) { StringIO.new }

      before { create_file(config_name, ['speedups:', '  "a\eb\nc": false']) }

      it 'prints the name escaped on a single line', :aggregate_failures do
        expect { described_class.execute(err: err) }.to raise_error(SystemExit)
        expect(err.string).to end_with("unknown speedup 'a\\x1Bb\\x0Ac'\n")
      end
    end

    context 'with a speedup held back by the default warn mode' do
      let(:err) { StringIO.new }
      let(:out) { StringIO.new }

      before { create_file(config_name, ['speedups:', '  gsub_vs_tr: pending']) }

      it 'names it on the error stream' do
        described_class.execute(out: out, err: err)
        expect(err.string).to include('1 new speedup is held back: gsub_vs_tr')
      end

      it 'points at both ways to resolve it' do
        described_class.execute(out: out, err: err)
        expect(err.string).to include('Set new_speedups to `enable`', 'under `speedups:`')
      end

      it 'keeps the notice off the output stream' do
        described_class.execute(out: out, err: err)
        expect(out.string).not_to include('held back')
      end
    end

    context 'with several speedups held back' do
      let(:err) { StringIO.new }

      before do
        create_file(config_name, <<~YAML)
          speedups:
            gsub_vs_tr: pending
            sort_vs_sort_by: pending
        YAML
      end

      it 'pluralizes the notice' do
        described_class.execute(out: StringIO.new, err: err)
        expect(err.string).to include('2 new speedups are held back')
      end
    end

    context 'with a held-back speedup and new_speedups set to enable' do
      let(:err) { StringIO.new }

      before do
        create_file(config_name, ['speedups:', '  gsub_vs_tr: pending', 'new_speedups: enable'])
      end

      it 'says nothing, because nothing is being held back' do
        described_class.execute(out: StringIO.new, err: err)
        expect(err.string).to be_empty
      end
    end

    context 'with a held-back speedup and new_speedups set to disable' do
      let(:err) { StringIO.new }

      before do
        create_file(config_name, ['speedups:', '  gsub_vs_tr: pending', 'new_speedups: disable'])
      end

      it 'says nothing, because the user already decided' do
        described_class.execute(out: StringIO.new, err: err)
        expect(err.string).to be_empty
      end
    end

    context 'with a speedup the shipped defaults hold back' do
      include_context 'with a shipped speedup held back'

      let(:out) { StringIO.new }

      before { create_file('user.rb', "'a'.gsub('b', 'c')") }

      it 'reports no offense and does not exit', :aggregate_failures do
        expect { described_class.execute(out: out, err: StringIO.new) }.not_to raise_error
        expect(out.string).to include('1 file inspected, 0 offenses detected')
      end
    end

    context 'with a named directory whose files are all excluded' do
      let(:argv) { ['vendor'] }
      let(:out) { StringIO.new }
      let(:err) { StringIO.new }

      before { create_file('vendor/a.rb', '[].shuffle.first') }

      it 'says on the error stream that nothing was scanned', :aggregate_failures do
        described_class.execute(out: out, err: err)
        expect(err.string).to start_with("fastererer: every Ruby file in 'vendor' is excluded")
        expect(out.string).to eq("0 files inspected, 0 offenses detected\n")
      end
    end

    context 'with no path given and every file excluded' do
      let(:err) { StringIO.new }

      before { create_file('vendor/a.rb', '[].sample') }

      it 'names the directory, the likely causes and the way to scan a file anyway' do
        described_class.execute(out: StringIO.new, err: err)
        expect(err.string).to eq(<<~NOTICE)
          fastererer: every Ruby file in '.' is excluded, so nothing was scanned.
          Check exclude_paths and the default excludes, or name a file directly to scan it anyway.
        NOTICE
      end
    end

    context 'with an unprintable name for a directory whose files are all excluded' do
      let(:argv) { ["a\eb"] }
      let(:err) { StringIO.new }

      before do
        create_file(config_name, ['exclude_paths:', "  - '**/*.rb'"])
        create_file("a\eb/user.rb", '[].sample')
      end

      it 'prints the name escaped' do
        described_class.execute(out: StringIO.new, err: err)
        expect(err.string).to include("'a\\x1Bb'")
      end
    end

    context 'with a named directory whose files are not all excluded' do
      let(:argv) { ['app'] }
      let(:err) { StringIO.new }

      before do
        create_file(config_name, ['exclude_paths:', "  - 'app/a.rb'"])
        create_file('app/a.rb', '[].sample')
        create_file('app/b.rb', '[].sample')
      end

      it 'prints no notice' do
        described_class.execute(out: StringIO.new, err: err)
        expect(err.string).to be_empty
      end
    end

    context 'with a named directory holding no Ruby files' do
      let(:argv) { ['empty'] }
      let(:err) { StringIO.new }

      before { Dir.mkdir('empty') }

      it 'prints no notice' do
        described_class.execute(out: StringIO.new, err: err)
        expect(err.string).to be_empty
      end
    end

    context 'with the init subcommand' do
      let(:argv) { ['init'] }

      it 'writes the starter config' do
        described_class.execute(out: StringIO.new, err: StringIO.new)
        expect(File).to exist(config_name)
      end
    end

    context 'with the init subcommand over an existing config' do
      let(:argv) { ['init'] }
      let(:err) { StringIO.new }

      before { create_file(config_name, 'speedups:') }

      it 'refuses and exits with the usage status', :aggregate_failures do
        expect do
          described_class.execute(out: StringIO.new, err:)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
        expect(err.string).to include('already exists')
      end
    end

    context 'with the init subcommand and --force' do
      let(:argv) { %w[init --force] }

      before { create_file(config_name, 'speedups:') }

      it 'overwrites without aborting', :aggregate_failures do
        expect do
          described_class.execute(out: StringIO.new, err: StringIO.new)
        end.not_to raise_error
        expect(File.read(config_name)).to include("\nnew_speedups: enable\n")
      end
    end

    context 'with the init subcommand and a file that cannot be written' do
      let(:argv) { %w[init --force] }
      let(:err) { StringIO.new }

      before do
        Dir.mkdir("a\eb")
        Dir.mkdir("a\eb/#{config_name}")
      end

      it 'prints one escaped line and exits with the usage status', :aggregate_failures do
        expect do
          Dir.chdir("a\eb") { described_class.execute(out: StringIO.new, err:) }
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
        expect(err.string).to match(%r{\ACannot write .+/a\\x1Bb/\.fastererer\.yml: .+\n\z})
      end
    end

    context 'with an unknown flag after init' do
      let(:argv) { %w[init --nope] }
      let(:err) { StringIO.new }

      it 'names the flag and exits with the usage status', :aggregate_failures do
        expect do
          described_class.execute(out: StringIO.new, err:)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
        expect(err.string).to eq("invalid option: --nope\n")
      end
    end

    context 'with a path after init' do
      let(:argv) { %w[init --force some/dir] }
      let(:err) { StringIO.new }

      it 'writes nothing and exits with the usage status', :aggregate_failures do
        expect do
          described_class.execute(out: StringIO.new, err:)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
        expect(err.string).to eq("'init' takes no path, but was given some/dir\n")
        expect(File).not_to exist(config_name)
      end
    end

    context 'with arguments after init in different encodings' do
      let(:argv) { ['init', "a\xFF", 'é'] }
      let(:err) { StringIO.new }

      it 'names them all and exits with the usage status', :aggregate_failures do
        expect do
          described_class.execute(out: StringIO.new, err:)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
        expect(err.string).to eq("'init' takes no path, but was given a\uFFFD é\n")
      end
    end

    context 'with init somewhere other than first' do
      let(:argv) { %w[--no-color init] }
      let(:err) { StringIO.new }

      it 'says where it belongs and points at the escape hatch', :aggregate_failures do
        expect do
          described_class.execute(out: StringIO.new, err:)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
        expect(err.string).to include('must be the first argument').and include('./init')
      end
    end

    context 'with --help after init' do
      let(:argv) { %w[init --help] }
      let(:out) { StringIO.new }

      it 'prints the init usage rather than the scan usage', :aggregate_failures do
        expect do
          described_class.execute(out:, err: StringIO.new)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(0) }
        expect(out.string).to include('Usage: fastererer init [--force]')
      end
    end

    %w[-v --version].each do |flag|
      context "with #{flag} after init" do
        let(:argv) { ['init', flag] }
        let(:out) { StringIO.new }

        it 'prints the version to the injected stream and exits 0', :aggregate_failures do
          expect do
            described_class.execute(out:, err: StringIO.new)
          end.to raise_error(SystemExit) { |error| expect(error.status).to eq(0) }
          expect(out.string).to eq("#{Fastererer::VERSION}\n")
          expect(File).not_to exist(config_name)
        end
      end
    end

    context 'with a path literally named init' do
      let(:argv) { ['./init'] }

      before { create_file('init/user.rb', '[].shuffle.first') }

      it 'scans it rather than installing a config', :aggregate_failures do
        expect do
          described_class.execute(out: StringIO.new, err: StringIO.new)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
      end
    end

    context 'with --show-config' do
      let(:argv) { ['--show-config'] }
      let(:out) { StringIO.new }

      it 'prints the effective configuration without scanning', :aggregate_failures do
        described_class.execute(out:, err: StringIO.new)
        expect(out.string).to include('Speedups').and include('Exclude paths')
        expect(out.string).not_to include('inspected')
      end
    end

    context 'with --show-config and a config that cannot be loaded' do
      let(:argv) { ['--show-config'] }
      let(:out) { StringIO.new }
      let(:err) { StringIO.new }

      before { create_file(config_name, 'speedups: [') }

      it 'prints only one line, on stderr, and exits 2', :aggregate_failures do
        expect do
          described_class.execute(out:, err:)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
        expect(out.string).to be_empty
        expect(err.string).to match(/\ACannot load .+\.fastererer\.yml: .+\n\z/)
      end
    end

    %w[--format=json app].each do |argument|
      context "with --show-config and #{argument}" do
        let(:argv) { ['--show-config', argument] }
        let(:out) { StringIO.new }
        let(:err) { StringIO.new }

        it 'prints no report and exits with the usage status', :aggregate_failures do
          expect do
            described_class.execute(out:, err:)
          end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
          expect(out.string).to be_empty
          expect(err.string).to start_with('--show-config takes no path or --format')
        end
      end
    end

    context 'with --help' do
      let(:argv) { ['--help'] }
      let(:out) { StringIO.new }

      it 'prints the usage banner to the injected stream and exits 0', :aggregate_failures do
        expect do
          described_class.execute(out:, err: StringIO.new)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(0) }
        expect(out.string).to start_with('Usage: fastererer [options] [path]')
      end

      it 'lists the init command in line with the options', :aggregate_failures do
        expect { described_class.execute(out:, err: StringIO.new) }.to raise_error(SystemExit)
        expect(out.string).to match(/^ {4}init {29}Write a starter/)
      end

      it 'lists every format', :aggregate_failures do
        expect { described_class.execute(out:, err: StringIO.new) }.to raise_error(SystemExit)
        expect(out.string).to include('format: text, json, rdjsonl, github')
      end
    end

    context 'with --version' do
      let(:argv) { ['--version'] }
      let(:out) { StringIO.new }

      it 'prints the version to the injected stream and exits 0', :aggregate_failures do
        expect do
          described_class.execute(out:, err: StringIO.new)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(0) }
        expect(out.string).to eq("#{Fastererer::VERSION}\n")
      end
    end

    context 'with a new_speedups mode outside the known set' do
      # An unparsable file named directly is the one scan that never reads the config itself
      let(:argv) { ['user.rb'] }
      let(:out) { StringIO.new }
      let(:err) { StringIO.new }

      before do
        create_file(config_name, ['new_speedups: sometimes'])
        create_file('user.rb', 'def')
      end

      it 'reports the problem without scanning and exits 2', :aggregate_failures do
        expect do
          described_class.execute(out: out, err: err)
        end.to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
        expect(out.string).to be_empty
        expect(err.string).to include('new_speedups must be one of')
      end
    end
  end

  describe '.parse_options' do
    let(:out) { StringIO.new }

    it 'takes the first non-flag argument as the path' do
      expect(described_class.parse_options(['lib'], out:)).to include(path: 'lib')
    end

    it 'leaves the path nil when only flags are given' do
      expect(described_class.parse_options(['--no-color'], out:)[:path]).to be_nil
    end

    it 'records --format' do
      expect(described_class.parse_options(['--format', 'json'], out:)).to include(format: 'json')
    end

    it 'records --no-color' do
      expect(described_class.parse_options(['--no-color'], out:)).to include(no_color: true)
    end

    it 'rejects an unknown flag' do
      expect do
        described_class.parse_options(['--nope'], out:)
      end.to raise_error(OptionParser::InvalidOption)
    end
  end
end
