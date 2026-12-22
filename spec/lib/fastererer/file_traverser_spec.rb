# frozen_string_literal: true

require 'spec_helper'

describe Fastererer::FileTraverser do
  include FileHelper

  include_context 'isolated environment'

  let(:quiet_formatter) do
    Fastererer::Formatters::TextFormatter.new(out: StringIO.new, err: StringIO.new)
  end

  describe '#traverse' do
    let(:out) { StringIO.new }
    let(:formatter) { Fastererer::Formatters::TextFormatter.new(out: out, err: StringIO.new) }
    let(:file_traverser) { described_class.new('.', formatter: formatter) }

    before { Fastererer::Painter.disable! }

    after { Fastererer::Painter.enable! }

    context 'with an offense in a scanned file' do
      before do
        create_file('user.rb', ['x = 1', 'y = [1, 2].shuffle.first'])
        file_traverser.traverse
      end

      it 'renders the offending line with its catalog explanation' do
        explanation = Fastererer::Explanation.new(:shuffle_first_vs_sample)

        expect(out.string).to include("user.rb:2: W: #{explanation}")
      end

      it 'reports the file and offense counts' do
        expect(out.string).to include('1 file inspected, 1 offense detected')
      end
    end

    context 'with the offense rule disabled in config' do
      before do
        create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME,
                    ['speedups:', '  shuffle_first_vs_sample: false'])
        create_file('user.rb', '[1, 2].shuffle.first')
        file_traverser.traverse
      end

      it 'leaves the offense out of the rendered output' do
        expect(out.string).not_to include('Performance/ShuffleFirstVsSample')
      end

      it 'leaves the offense out of the statistics count' do
        expect(out.string).to include('1 file inspected, 0 offenses detected')
      end

      it 'does not report offenses found' do
        expect(file_traverser).not_to be_offenses_found
      end
    end

    context 'with one of two offense rules disabled in config' do
      before do
        create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME,
                    ['speedups:', '  keys_each_vs_each_key: false'])
        create_file('user.rb', ['[1, 2].shuffle.first', '{}.keys.each { |key| key }'])
        file_traverser.traverse
      end

      it 'renders the offense from the enabled rule' do
        expect(out.string).to include('user.rb:1: W: Performance/ShuffleFirstVsSample')
      end

      it 'omits the offense from the disabled rule' do
        expect(out.string).not_to include('Performance/KeysEachVsEachKey')
      end

      it 'counts only the offenses it reports' do
        expect(out.string).to include('1 file inspected, 1 offense detected')
      end
    end

    context 'with one of two rules broken by the same call disabled in config' do
      before do
        create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME,
                    ['speedups:', '  block_vs_symbol_to_proc: false'])
        create_file('user.rb', '[1, 2].reverse.each { |item| item.save }')
        file_traverser.traverse
      end

      it 'renders the offense from the enabled rule' do
        expect(out.string).to include('user.rb:1: W: Performance/ReverseEachVsReverseEach')
      end

      it 'omits the offense from the disabled rule' do
        expect(out.string).not_to include('Performance/BlockVsSymbolToProc')
      end

      it 'counts only the offense it reports' do
        expect(out.string).to include('1 file inspected, 1 offense detected')
      end
    end
  end

  describe 'config_file' do
    context 'with no config file' do
      let(:file_traverser) { described_class.new('.') }

      it 'returns nil_config_file' do
        expect(file_traverser.config_file).to eq(file_traverser.send(:nil_config_file))
      end
    end

    context 'with empty config file' do
      before { create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, '') }

      let(:file_traverser) { described_class.new('.') }

      it 'returns nil_config_file' do
        expect(file_traverser.config_file).to eq(file_traverser.send(:nil_config_file))
      end
    end

    context 'with missing exclude_paths key' do
      before { create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, ['speedups:']) }

      let(:file_traverser) { described_class.new('.') }

      it 'returns nil_config_file' do
        expect(file_traverser.config_file).to eq(file_traverser.send(:nil_config_file))
      end
    end

    context 'with speedups content but no exclude_paths' do
      let(:config_file_content) do
        "speedups:\n  " \
          'keys_each_vs_each_key: true'
      end
      let(:file_traverser) { described_class.new('.') }

      before { create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content) }

      it 'returns config_file with added exclude paths key' do
        expect(file_traverser.config_file)
          .to eq('speedups' => { 'keys_each_vs_each_key' => true }, 'exclude_paths' => [])
      end
    end

    context 'with exclude_paths content but no speedups' do
      let(:config_file_content) do
        "exclude_paths:\n  " \
          "- 'spec/support/analyzer/*.rb'"
      end
      let(:file_traverser) { described_class.new('.') }

      before { create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content) }

      it 'returns config_file with added speedups key' do
        expect(file_traverser.config_file)
          .to eq('speedups' => {}, 'exclude_paths' => ['spec/support/analyzer/*.rb'])
      end
    end

    context 'with exclude_paths and speedups content' do
      let(:config_file_content) do
        "speedups:\n  " \
          "keys_each_vs_each_key: true\n" \
          "exclude_paths:\n  " \
          "- 'spec/support/analyzer/*.rb'"
      end
      let(:file_traverser) { described_class.new('.') }

      before { create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content) }

      it 'returns config_file' do
        expect(file_traverser.config_file)
          .to eq('speedups' => { 'keys_each_vs_each_key' => true },
                 'exclude_paths' => ['spec/support/analyzer/*.rb'])
      end
    end

    context 'with empty values' do
      before do
        create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME,
                    ['speedups:', '', 'exclude_paths:'])
      end

      let(:file_traverser) { described_class.new('.') }

      it 'returns nil_config_file' do
        expect(file_traverser.config_file).to eq(file_traverser.send(:nil_config_file))
      end
    end
  end

  describe '#offenses_found?' do
    let(:file_traverser) { described_class.new('.', formatter: quiet_formatter) }

    context 'when a scanned file has an offense' do
      before do
        create_file('user.rb', '[].shuffle.first')
        file_traverser.traverse
      end

      it 'is true' do
        expect(file_traverser).to be_offenses_found
      end
    end

    context 'when no scanned file has an offense' do
      before do
        create_file('user.rb', '[].sample')
        file_traverser.traverse
      end

      it 'is false' do
        expect(file_traverser).not_to be_offenses_found
      end
    end
  end

  describe '#path_missing?' do
    it 'is true for a path that does not exist' do
      expect(described_class.new('no_such_path')).to be_path_missing
    end

    it 'is false for a file that exists' do
      create_file('user.rb', '[].sample')
      expect(described_class.new('user.rb')).not_to be_path_missing
    end

    it 'is false for a directory that exists' do
      expect(described_class.new('.')).not_to be_path_missing
    end
  end

  describe 'scannable files' do
    let(:file_traverser) { described_class.new(argument) }

    context 'with no ARGV' do
      let(:argument) { '.' }

      # rubocop:disable RSpec/NestedGroups
      context 'when no files in folder' do
        it 'returns empty array' do
          expect(file_traverser.scannable_files).to eq([])
        end
      end

      context 'with only a non-ruby file inside' do
        before { create_file('something.yml') }

        it 'returns empty array' do
          expect(file_traverser.scannable_files).to eq([])
        end
      end

      context 'with a ruby file inside' do
        let(:file_name) { 'something.rb' }

        before { create_file(file_name) }

        it 'returns array with that file inside' do
          expect(file_traverser.scannable_files).to eq([file_name])
        end
      end

      context 'with a ruby file inside that is ignored' do
        let(:file_name) { 'something.rb' }

        let(:config_file_content) do
          "exclude_paths:\n  " \
            "- '#{file_name}'"
        end

        before do
          create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content)
          create_file(file_name)
        end

        it 'returns empty array' do
          expect(file_traverser.scannable_files).to eq([])
        end
      end

      context 'with a ruby file inside that is not ignored' do
        let(:file_name) { 'something.rb' }

        let(:config_file_content) do
          "exclude_paths:\n  " \
            "- 'sumthing.rb'"
        end

        before do
          create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content)
          create_file(file_name)
        end

        it 'returns empty array' do
          expect(file_traverser.scannable_files).to eq([file_name])
        end
      end

      context 'with nested ruby files' do
        before do
          create_file('something.rb')
          create_file('nested/something.rb')
        end

        it 'returns files properly' do
          expect(file_traverser.scannable_files)
            .to contain_exactly('something.rb', 'nested/something.rb')
        end
      end

      context 'with nested ruby files explicitly ignored' do
        let(:config_file_content) do
          "exclude_paths:\n  " \
            "- 'nested/something.rb'"
        end

        before do
          create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content)
          create_file('something.rb')
          create_file('nested/something.rb')
        end

        it 'returns unignored files' do
          expect(file_traverser.scannable_files).to contain_exactly('something.rb')
        end
      end

      context 'with nested ruby files ignored via *' do
        let(:config_file_content) do
          "exclude_paths:\n  " \
            "- 'nested/*'"
        end

        before do
          create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content)
          create_file('something.rb')
          create_file('nested/something.rb')
        end

        it 'returns unignored files' do
          expect(file_traverser.scannable_files).to contain_exactly('something.rb')
        end
      end

      context 'with unnested ruby files ignored' do
        let(:config_file_content) do
          "exclude_paths:\n  " \
            "- 'something.rb'"
        end

        before do
          create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content)
          create_file('something.rb')
          create_file('nested/something.rb')
        end

        it 'returns unignored files' do
          expect(file_traverser.scannable_files).to contain_exactly('nested/something.rb')
        end
      end
      # rubocop:enable RSpec/NestedGroups
    end

    context 'with one file argument' do
      let(:argument) { 'something.rb' }

      # rubocop:disable RSpec/NestedGroups
      context 'without a config file' do
        before { create_file('something.rb') }

        it 'returns that file' do
          expect(file_traverser.scannable_files).to contain_exactly(argument)
        end
      end

      context 'with a config file ignoring it' do
        let(:config_file_content) do
          "exclude_paths:\n  " \
            "- 'something.rb'"
        end

        before do
          create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content)
          create_file('something.rb')
        end

        it 'returns empty array' do
          expect(file_traverser.scannable_files).to be_empty
        end
      end
      # rubocop:enable RSpec/NestedGroups
    end

    context 'with one folder argument' do
      let(:argument) { 'nested/' }

      let(:file_names) { ['nested/something.rb', 'nested/something_else.rb'] }

      # rubocop:disable RSpec/NestedGroups
      context 'without a config file' do
        before { file_names.each { |file_name| create_file(file_name) } }

        it 'returns those files' do
          expect(file_traverser.scannable_files).to match_array(file_names)
        end
      end

      context 'with a config file ignoring it' do
        let(:config_file_content) do
          "exclude_paths:\n  " \
            "- 'nested/*'"
        end

        before do
          create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, config_file_content)
          file_names.each { |file_name| create_file(file_name) }
        end

        it 'returns empty array' do
          expect(file_traverser.scannable_files).to be_empty
        end
      end
      # rubocop:enable RSpec/NestedGroups
    end

    context 'with a folder argument containing glob metacharacters' do
      let(:argument) { 'pkg[1]' }

      before { create_file('pkg[1]/something.rb') }

      it 'treats the name literally rather than as a pattern' do
        expect(file_traverser.scannable_files).to contain_exactly('pkg[1]/something.rb')
      end
    end

    context 'when a file is added after the first call' do
      let(:argument) { '.' }

      before do
        create_file('user.rb')
        file_traverser.scannable_files
        create_file('added_later.rb')
      end

      it 'keeps the original list' do
        expect(file_traverser.scannable_files).to contain_exactly('user.rb')
      end
    end
  end

  describe 'names outside ASCII' do
    context 'with a directory argument tagged as binary, as in an ASCII locale' do
      before { create_file('café/naïve.rb') }

      it 'lists a non-ASCII file inside it' do
        expect(described_class.new('café'.b).scannable_files).to eq(['café/naïve.rb'])
      end
    end

    context 'with an ASCII directory argument in an encoding other than UTF-8' do
      before { create_file('lib/café.rb') }

      it 'keeps the encoding of the names inside it' do
        directory = 'lib'.encode(Encoding::ISO_8859_1)
        expect(described_class.new(directory).scannable_files).to eq(['lib/café.rb'])
      end
    end

    context 'with an ignored file argument tagged as binary' do
      before do
        create_file(Fastererer::FileTraverser::CONFIG_FILE_NAME, "exclude_paths:\n  - 'café.rb'")
        create_file('café.rb')
      end

      it 'leaves the file out' do
        expect(described_class.new('café.rb'.b).scannable_files).to eq([])
      end
    end

    context 'with a file name that is not valid UTF-8' do
      before do
        allow(Dir).to receive(:glob).and_call_original
        allow(Dir).to receive(:glob).with('**/*.rb', base: '.').and_return(["a\xFF.rb"])
      end

      it 'lists the name with its bytes unchanged, so the file can be opened' do
        expect(described_class.new('.').scannable_files).to eq(["a\xFF.rb"])
      end
    end
  end

  describe 'non-existent path' do
    let(:out) { StringIO.new }
    let(:err) { StringIO.new }
    let(:formatter) { Fastererer::Formatters::TextFormatter.new(out: out, err: err) }
    let(:file_traverser) { described_class.new('no_such_path', formatter: formatter) }

    before { Fastererer::Painter.disable! }

    after { Fastererer::Painter.enable! }

    it 'routes a missing-path message to stderr' do
      file_traverser.traverse
      expect(err.string).to include('No such file or directory')
    end

    it 'counts the missing path as no files inspected' do
      file_traverser.traverse
      expect(out.string).to include('0 files inspected, 0 offenses detected')
    end

    it 'finds nothing to scan' do
      expect(file_traverser.scannable_files).to be_empty
    end
  end

  describe 'parse errors' do
    before do
      create_file('user.rb', '[]*/sa*()')
      file_traverser.traverse
    end

    let(:file_traverser) { described_class.new('.', formatter: quiet_formatter) }

    it 'has errors', :aggregate_failures do
      error = file_traverser.parse_error_paths.first

      expect(file_traverser.parse_error_paths.count).to eq(1)
      expect(error).to have_attributes(file_path: 'user.rb', error_class: Fastererer::ParseError)
    end
  end

  describe 'unexpected scan errors' do
    let(:file_traverser) { described_class.new('.', formatter: quiet_formatter) }
    let(:analyzer) { instance_double(Fastererer::Analyzer) }

    before do
      create_file('user.rb', 'puts 1')
      allow(Fastererer::Analyzer).to receive(:new).and_return(analyzer)
    end

    it 'does not swallow programming errors' do
      allow(analyzer).to receive(:scan).and_raise(NoMethodError, 'boom')

      expect { file_traverser.traverse }.to raise_error(NoMethodError, 'boom')
    end

    it 'reports a file-read error as unprocessable instead of raising', :aggregate_failures do
      allow(analyzer).to receive(:scan).and_raise(Errno::EACCES)

      expect { file_traverser.traverse }.not_to raise_error

      error = file_traverser.parse_error_paths.first
      expect(error).to have_attributes(error_class: Errno::EACCES)
    end

    it 'reports a stack overflow as unprocessable instead of aborting', :aggregate_failures do
      allow(analyzer).to receive(:scan).and_raise(SystemStackError)

      expect { file_traverser.traverse }.not_to raise_error

      error = file_traverser.parse_error_paths.first
      expect(error).to have_attributes(error_class: SystemStackError)
    end

    it 'reports an encoding error as unprocessable instead of aborting', :aggregate_failures do
      allow(analyzer).to receive(:scan).and_raise(Encoding::CompatibilityError)

      expect { file_traverser.traverse }.not_to raise_error

      error = file_traverser.parse_error_paths.first
      expect(error).to have_attributes(error_class: Encoding::CompatibilityError)
    end
  end

  describe Fastererer::ErrorData do
    describe '#to_s' do
      let(:joined_error) { 'café.rb - Fastererer::ParseError - éé: no such local variable' }
      let(:message) { 'éé: no such local variable' }

      it 'joins a path to a message in another encoding' do
        latin_message = message.encode(Encoding::ISO_8859_1)
        error_data = described_class.new('café.rb', Fastererer::ParseError, latin_message)
        expect(error_data.to_s).to eq(joined_error)
      end

      it 'joins a path tagged as binary to a non-ASCII message' do
        error_data = described_class.new('café.rb'.b, Fastererer::ParseError, message)
        expect(error_data.to_s).to eq(joined_error)
      end
    end
  end
end
