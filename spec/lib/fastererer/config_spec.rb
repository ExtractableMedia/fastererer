# frozen_string_literal: true

require 'spec_helper'
require 'pathname'

describe Fastererer::Config do
  include FileHelper

  let(:root) { Pathname.new("#{File.dirname(__FILE__)}/../../..").cleanpath }
  let(:expected_location) { "#{root}/.fastererer.yml" }

  describe '#ignored_speedups' do
    include_context 'isolated environment'
    include_context 'with no shipped speedup held back'

    context 'with a speedup the project file switches off' do
      before { create_file(described_class::FILE_NAME, ['speedups:', '  gsub_vs_tr: false']) }

      it 'ignores it' do
        expect(described_class.new.ignored_speedups).to contain_exactly(:gsub_vs_tr)
      end
    end

    context 'with a speedup the project file leaves on' do
      before { create_file(described_class::FILE_NAME, ['speedups:', '  gsub_vs_tr: true']) }

      it 'does not ignore it' do
        expect(described_class.new.ignored_speedups).not_to include(:gsub_vs_tr)
      end
    end

    context 'with a speedup the project file does not mention' do
      before { create_file(described_class::FILE_NAME, ['speedups:', '  sort_vs_sort_by: false']) }

      it 'keeps the shipped default, leaving it enabled' do
        expect(described_class.new.ignored_speedups).not_to include(:gsub_vs_tr)
      end
    end

    context 'with a speedup key carrying no value' do
      before { create_file(described_class::FILE_NAME, ['speedups:', '  gsub_vs_tr:']) }

      it 'inherits the shipped default rather than reading the nil as off' do
        expect(described_class.new.ignored_speedups).not_to include(:gsub_vs_tr)
      end
    end

    context 'with a speedup key written as a symbol' do
      before { create_file(described_class::FILE_NAME, ['speedups:', '  :gsub_vs_tr: false']) }

      it 'ignores it' do
        expect(described_class.new.ignored_speedups).to contain_exactly(:gsub_vs_tr)
      end
    end

    context 'with no project config file' do
      it 'ignores nothing' do
        expect(described_class.new.ignored_speedups).to be_empty
      end
    end

    context 'with a pending speedup and new_speedups set to enable' do
      before { create_file(described_class::FILE_NAME, pending_config('enable')) }

      it 'turns it on' do
        expect(described_class.new.ignored_speedups).not_to include(:gsub_vs_tr)
      end
    end

    context 'with a pending speedup and new_speedups set to warn' do
      before { create_file(described_class::FILE_NAME, pending_config('warn')) }

      it 'holds it back' do
        expect(described_class.new.ignored_speedups).to contain_exactly(:gsub_vs_tr)
      end
    end

    context 'with a pending speedup and new_speedups set to disable' do
      before { create_file(described_class::FILE_NAME, pending_config('disable')) }

      it 'leaves it off' do
        expect(described_class.new.ignored_speedups).to contain_exactly(:gsub_vs_tr)
      end
    end

    context 'with a speedup the shipped defaults hold back' do
      include_context 'with a shipped speedup held back'

      it 'holds it back' do
        expect(described_class.new.ignored_speedups).to contain_exactly(:gsub_vs_tr)
      end

      it 'turns it on when the project names it, whatever the mode' do
        project_config = ['speedups:', '  gsub_vs_tr: true', 'new_speedups: disable']
        create_file(described_class::FILE_NAME, project_config)
        expect(described_class.new.ignored_speedups).to be_empty
      end
    end
  end

  describe '#pending_speedups' do
    include_context 'isolated environment'
    include_context 'with no shipped speedup held back'

    context 'with nothing marked pending' do
      it 'is empty' do
        expect(described_class.new.pending_speedups).to be_empty
      end
    end

    context 'with a speedup marked pending' do
      before { create_file(described_class::FILE_NAME, ['speedups:', '  gsub_vs_tr: pending']) }

      it 'names it' do
        expect(described_class.new.pending_speedups).to contain_exactly(:gsub_vs_tr)
      end
    end
  end

  describe '#held_back_speedups' do
    include_context 'isolated environment'
    include_context 'with a shipped speedup held back'

    it 'names the pending speedups when the mode is warn' do
      expect(described_class.new.held_back_speedups).to contain_exactly(:gsub_vs_tr)
    end

    %w[enable disable].each do |mode|
      it "is empty when the mode is #{mode}, because the project has decided" do
        create_file(described_class::FILE_NAME, "new_speedups: #{mode}")
        expect(described_class.new.held_back_speedups).to be_empty
      end
    end
  end

  describe '#new_speedups_mode' do
    include_context 'isolated environment'

    context 'with no project config file' do
      it 'holds new speedups back' do
        expect(described_class.new.new_speedups_mode).to eq(:warn)
      end
    end

    context 'with the mode set to enable' do
      before { create_file(described_class::FILE_NAME, ['new_speedups: enable']) }

      it 'reports enable' do
        expect(described_class.new.new_speedups_mode).to eq(:enable)
      end
    end

    context 'with the mode set to disable' do
      before { create_file(described_class::FILE_NAME, ['new_speedups: disable']) }

      it 'reports disable' do
        expect(described_class.new.new_speedups_mode).to eq(:disable)
      end
    end

    context 'with the mode set to pending' do
      before { create_file(described_class::FILE_NAME, ['new_speedups: pending']) }

      it 'treats it as a synonym for warn, for anyone arriving from RuboCop' do
        expect(described_class.new.new_speedups_mode).to eq(:warn)
      end
    end
  end

  describe '#ignored_files' do
    include_context 'isolated environment'

    before { create_file('vendor/gem.rb') }

    context 'with no project config file' do
      it 'globs the shipped default excludes' do
        expect(described_class.new.ignored_files).to contain_exactly('vendor/gem.rb')
      end
    end

    context 'with project exclude paths' do
      before do
        create_file(described_class::FILE_NAME, ['exclude_paths:', "  - 'app/*.rb'"])
        create_file('app/user.rb')
      end

      it 'globs the project paths alongside the defaults' do
        expect(described_class.new.ignored_files).to contain_exactly('vendor/gem.rb', 'app/user.rb')
      end
    end
  end

  describe '#file' do
    include_context 'isolated environment'

    context 'with no project config file' do
      it 'returns the shipped defaults verbatim' do
        expect(described_class.new.file).to eq(Fastererer::DefaultConfig.load)
      end

      it 'memoizes the result across calls' do
        config = described_class.new
        expect(config.file).to equal(config.file)
      end
    end

    context 'with a blank project config file' do
      before { create_file(described_class::FILE_NAME, '') }

      it 'falls back to the shipped defaults' do
        expect(described_class.new.file).to eq(Fastererer::DefaultConfig.load)
      end
    end

    context 'with a speedups key carrying no value' do
      before { create_file(described_class::FILE_NAME, ['speedups:']) }

      it 'keeps every shipped speedup' do
        expect(described_class.new.file[described_class::SPEEDUPS_KEY]).to eq(default_speedups)
      end
    end

    context 'with an exclude_paths key carrying no value' do
      before { create_file(described_class::FILE_NAME, ['exclude_paths:']) }

      it 'keeps the shipped excludes' do
        expect(described_class.new.file[described_class::EXCLUDE_PATHS_KEY]).to eq(default_excludes)
      end
    end

    context 'with a speedup the project file overrides' do
      before { create_file(described_class::FILE_NAME, ['speedups:', '  gsub_vs_tr: false']) }

      it 'lets the project value win' do
        speedups = described_class.new.file[described_class::SPEEDUPS_KEY]
        expect(speedups).to eq(default_speedups.merge('gsub_vs_tr' => false))
      end
    end

    context 'with project exclude paths' do
      before { create_file(described_class::FILE_NAME, ['exclude_paths:', "  - 'app/*.rb'"]) }

      it 'unions them with the shipped excludes rather than replacing them' do
        excludes = described_class.new.file[described_class::EXCLUDE_PATHS_KEY]
        expect(excludes).to eq(default_excludes + ['app/*.rb'])
      end
    end

    context 'with a new_speedups mode in the project file' do
      before { create_file(described_class::FILE_NAME, ['new_speedups: enable']) }

      it 'lets the project value win' do
        expect(described_class.new.file['new_speedups']).to eq('enable')
      end
    end

    context 'with a config that cannot be loaded' do
      let(:location) { File.join(Dir.pwd, described_class::FILE_NAME) }

      before { allow(YAML).to receive(:safe_load_file).and_call_original }

      {
        'a syntax error' => ['speedups: [', /\Adid not find .+ at line 2 column 1\z/],
        'a disallowed tag' => ['speedups: !ruby/object:Foo {}', /unspecified class: Foo\z/],
        'an alias' => ["a: &a {}\nspeedups: *a", /\Aaliases are not supported\z/],
        'a malformed number' => ['speedups: !!float abc', /\Ainvalid value for Float/],
        'a top-level list' => ['- speedups', /\Athe top level must be a mapping\z/],
        'a top-level string' => ['speedups', /\Athe top level must be a mapping\z/]
      }.each do |description, (content, problem)|
        it "names the file and the problem for #{description}", :aggregate_failures do
          create_file(described_class::FILE_NAME, content)
          expect { described_class.new.file }.to raise_error(Fastererer::ConfigError) do |error|
            expect(error.message).to start_with("Cannot load #{location}: ")
            expect(error.message.delete_prefix("Cannot load #{location}: ")).to match(problem)
          end
        end
      end

      [LoadError, SystemStackError].each do |error_class|
        it "names the file and the problem for a #{error_class}" do
          create_file(described_class::FILE_NAME)
          allow(YAML).to receive(:safe_load_file).with(location, any_args)
                                                 .and_raise(error_class, 'boom')
          message = "Cannot load #{location}: boom"
          expect { described_class.new.file }.to raise_error(Fastererer::ConfigError, message)
        end
      end
    end

    context 'when the config is a directory' do
      let(:location) { File.join(Dir.pwd, described_class::FILE_NAME) }

      before { Dir.mkdir(described_class::FILE_NAME) }

      it 'names the file only once' do
        expect do
          described_class.new.file
        end.to raise_error(Fastererer::ConfigError, "Cannot load #{location}: Is a directory")
      end
    end

    context 'when the path and the problem are in different encodings' do
      let(:directory) { File.expand_path('é') }

      before do
        locale_directory = directory.encode(Encoding::Windows_1252)
        location = "#{locale_directory}/.fastererer.yml"
        create_file(location)
        allow(Dir).to receive(:pwd).and_return(locale_directory)
        allow(YAML).to receive(:safe_load_file).and_call_original
        allow(YAML).to receive(:safe_load_file).with(location, any_args)
                                               .and_raise(ArgumentError, 'Fé'.encode('ISO-8859-1'))
      end

      it 'names both in UTF-8' do
        expect do
          described_class.new.file
        end.to raise_error(Fastererer::ConfigError, "Cannot load #{directory}/.fastererer.yml: Fé")
      end
    end
  end

  describe '#file_location' do
    it 'returns a file that is in the current dir (eg the project root)' do
      expect(described_class.new.file_location).to eq(expected_location)
    end

    it 'returns a file in an ancestor dir' do
      Dir.chdir("#{root}/spec/lib") do
        expect(described_class.new.file_location).to eq(expected_location)
      end
    end

    context 'with a working directory outside ASCII' do
      include_context 'isolated environment'

      it 'returns a UTF-8 path when the directory is tagged as binary' do
        create_file('café/.fastererer.yml')
        directory = File.expand_path('café')
        allow(Dir).to receive(:pwd).and_return(directory.b)
        expect(described_class.new.file_location).to eq("#{directory}/.fastererer.yml")
      end

      it 'returns a file in a directory named in the encoding of the locale' do
        directory = File.join(Dir.pwd, 'café'.encode(Encoding::ISO_8859_1))
        create_file("#{directory}/.fastererer.yml")
        allow(Dir).to receive(:pwd).and_return(directory)
        expect(described_class.new.file_location).to eq("#{directory}/.fastererer.yml")
      end

      it 'searches the ancestors of a valid directory name that ascend cannot split' do
        directory = File.join(Dir.pwd, '更新'.encode(Encoding::EUC_JP))
        create_file("#{directory}/.fastererer.yml")
        allow(Dir).to receive(:pwd).and_return("#{directory}/sub")
        expect(described_class.new.file_location).to eq("#{directory}/.fastererer.yml")
      end

      it 'searches the ancestors of a directory that is not valid UTF-8' do
        create_file('.fastererer.yml')
        directory = Dir.pwd
        allow(Dir).to receive(:pwd).and_return("#{directory}/a\xFFb")
        expect(described_class.new.file_location).to eq("#{directory}/.fastererer.yml")
      end
    end

    it 'returns nil when there is no ancestor file' do
      Dir.mktmpdir do |dir|
        Dir.chdir(dir) { expect(described_class.new.file_location).to be_nil }
      end
    end
  end

  describe '#default_config' do
    it 'is deep frozen, so a merged copy cannot mutate it' do
      expect(described_class.new.default_config[described_class::SPEEDUPS_KEY]).to be_frozen
    end
  end

  describe '#project_config' do
    include_context 'isolated environment'

    it 'is empty with no project config file' do
      expect(described_class.new.project_config).to eq({})
    end

    it 'reads the file once, since the report asks for it once per speedup' do
      create_file(described_class::FILE_NAME, 'speedups:')
      config = described_class.new
      expect(config.project_config).to equal(config.project_config)
    end
  end

  private

  def pending_config(mode)
    ['speedups:', '  gsub_vs_tr: pending', "new_speedups: #{mode}"]
  end

  def default_speedups
    Fastererer::DefaultConfig.load[described_class::SPEEDUPS_KEY]
  end

  def default_excludes
    Fastererer::DefaultConfig.load[described_class::EXCLUDE_PATHS_KEY]
  end
end
