# frozen_string_literal: true

require 'spec_helper'
require 'pathname'
require 'tmpdir'

describe Fastererer::Config do
  let(:root) { Pathname.new("#{File.dirname(__FILE__)}/../../..").cleanpath }
  let(:expected_location) { "#{root}/.fastererer.yml" }

  describe '#ignored_speedups' do
    include FileHelper

    include_context 'isolated environment'

    it 'returns the speedups the config switches off' do
      create_file(described_class::FILE_NAME, ['speedups:', '  gsub_vs_tr: false'])
      expect(described_class.new.ignored_speedups).to eq([:gsub_vs_tr])
    end

    it 'omits the speedups the config leaves on' do
      create_file(described_class::FILE_NAME, ['speedups:', '  gsub_vs_tr: true'])
      expect(described_class.new.ignored_speedups).to be_empty
    end

    it 'ignores nothing when there is no config file' do
      expect(described_class.new.ignored_speedups).to be_empty
    end
  end

  describe '#file' do
    let(:nil_file) { { 'speedups' => {}, 'exclude_paths' => [] } }

    context 'without an ancestor file' do
      around { |example| Dir.mktmpdir { |dir| Dir.chdir(dir) { example.run } } }

      it 'returns the nil_file fallback' do
        expect(described_class.new.file).to eq(nil_file)
      end

      it 'memoizes the result across calls' do
        config = described_class.new
        expect(config.file).to equal(config.file)
      end
    end

    it 'calls YAML.load_file at most once when a config exists' do
      config = described_class.new
      allow(YAML).to receive(:load_file).and_call_original
      2.times { config.file }
      expect(YAML).to have_received(:load_file).once
    end

    context 'with a config that cannot be loaded' do
      include FileHelper

      include_context 'isolated environment'

      let(:location) { File.join(Dir.pwd, described_class::FILE_NAME) }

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
          allow(YAML).to receive(:load_file).and_raise(error_class, 'boom')
          expect do
            described_class.new.file
          end.to raise_error(Fastererer::ConfigError, "Cannot load #{location}: boom")
        end
      end
    end

    context 'when the config is a directory' do
      include_context 'isolated environment'

      let(:location) { File.join(Dir.pwd, described_class::FILE_NAME) }

      before { Dir.mkdir(described_class::FILE_NAME) }

      it 'names the file only once' do
        expect do
          described_class.new.file
        end.to raise_error(Fastererer::ConfigError, "Cannot load #{location}: Is a directory")
      end
    end

    context 'when the path and the problem are in different encodings' do
      include FileHelper

      include_context 'isolated environment'

      let(:directory) { File.expand_path('é') }

      before do
        locale_directory = directory.encode(Encoding::Windows_1252)
        create_file("#{locale_directory}/.fastererer.yml")
        allow(Dir).to receive(:pwd).and_return(locale_directory)
        allow(YAML).to receive(:load_file).and_raise(ArgumentError, 'Fé'.encode('ISO-8859-1'))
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
      include FileHelper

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
end
