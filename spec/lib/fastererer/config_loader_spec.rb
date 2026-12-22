# frozen_string_literal: true

require 'spec_helper'

describe Fastererer::ConfigLoader do
  include FileHelper

  include_context 'isolated environment'

  let(:path) { 'config.yml' }

  describe '.load' do
    context 'with speedups and exclude paths' do
      before do
        create_file(path, ['speedups:', '  gsub_vs_tr: false', 'exclude_paths:', "  - 'a'"])
      end

      it 'returns both sections' do
        sections = described_class.load(path)
        expect(sections).to eq('speedups' => { 'gsub_vs_tr' => false }, 'exclude_paths' => ['a'])
      end
    end

    context 'with a new_speedups mode' do
      before { create_file(path, ['new_speedups: enable']) }

      it 'keeps the mode' do
        expect(described_class.load(path)['new_speedups']).to eq('enable')
      end
    end

    context 'with no new_speedups mode' do
      before { create_file(path, ['speedups:', '  gsub_vs_tr: false']) }

      it 'omits the key, so the default is inherited on merge' do
        expect(described_class.load(path)).not_to have_key('new_speedups')
      end
    end

    context 'with a blank file' do
      before { create_file(path, '') }

      it 'returns empty sections' do
        expect(described_class.load(path)).to eq('speedups' => {}, 'exclude_paths' => [])
      end
    end

    context 'with sections present but valueless' do
      before { create_file(path, ['speedups:', 'exclude_paths:']) }

      it 'returns empty sections' do
        expect(described_class.load(path)).to eq('speedups' => {}, 'exclude_paths' => [])
      end
    end

    context 'with a speedup entry carrying no value' do
      before { create_file(path, ['speedups:', '  gsub_vs_tr:']) }

      it 'drops the entry, so the default is inherited on merge' do
        expect(described_class.load(path)['speedups']).to be_empty
      end
    end

    context 'with section keys written as symbols' do
      let(:sections) do
        {
          'speedups' => { 'gsub_vs_tr' => false },
          'exclude_paths' => ['a'],
          'new_speedups' => 'enable'
        }
      end

      before do
        create_file(path, <<~YAML)
          :speedups:
            :gsub_vs_tr: false
          :exclude_paths:
            - 'a'
          :new_speedups: enable
        YAML
      end

      it 'reads every section' do
        expect(described_class.load(path)).to eq(sections)
      end
    end

    context 'with a speedup key written as a symbol' do
      before { create_file(path, ['speedups:', '  :gsub_vs_tr: false']) }

      it 'returns the key as text' do
        expect(described_class.load(path)['speedups']).to eq('gsub_vs_tr' => false)
      end
    end

    context 'with a speedup key that YAML does not read as text' do
      before { create_file(path, ['speedups:', '  1: false']) }

      it 'reports the speedup as unknown' do
        problem = "Cannot load #{path}: unknown speedup '1'"
        expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, problem)
      end
    end

    { 'set to false' => 'false', 'carrying no value' => '' }.each do |description, value|
      context "with an unknown speedup #{description}" do
        before { create_file(path, ['speedups:', "  gsub_vs_trr: #{value}"]) }

        it 'names the file and the speedup' do
          problem = "Cannot load #{path}: unknown speedup 'gsub_vs_trr'"
          expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, problem)
        end
      end
    end

    context 'with an unknown setting carrying no value' do
      before { create_file(path, ['speedup:']) }

      it 'names the file and the setting' do
        problem = "Cannot load #{path}: unknown setting 'speedup'"
        expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, problem)
      end
    end

    context 'with an unknown setting' do
      before { create_file(path, ['speedup:', '  gsub_vs_tr: false']) }

      it 'names the file and the setting' do
        problem = "Cannot load #{path}: unknown setting 'speedup'"
        expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, problem)
      end
    end

    context 'with each supported speedup value' do
      let(:speedups) do
        { 'gsub_vs_tr' => true, 'module_eval' => false, 'sort_vs_sort_by' => 'pending' }
      end

      before { create_file(path, { 'speedups' => speedups }.to_yaml) }

      it 'keeps the values' do
        expect(described_class.load(path)['speedups']).to eq(speedups)
      end
    end

    ['disable', "'false'", '0', '[]'].each do |value|
      context "with a speedup set to #{value}" do
        before { create_file(path, ['speedups:', "  gsub_vs_tr: #{value}"]) }

        it 'names the speedup and the supported values' do
          expect do
            described_class.load(path)
          end.to raise_error(Fastererer::ConfigError, /gsub_vs_tr must be true, false or pending/)
        end
      end
    end

    context 'with several unknown speedups in different encodings' do
      before { create_file(path, ['speedups:', '  é: false', '  !binary "/w==": false']) }

      it 'names every one in UTF-8' do
        problem = "Cannot load #{path}: unknown speedup 'é', '\uFFFD'"
        expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, problem)
      end
    end

    context 'with an exclude_paths entry carrying no value' do
      before { create_file(path, ['exclude_paths:', '  -', "  - 'a'"]) }

      it 'drops the entry' do
        expect(described_class.load(path)['exclude_paths']).to eq(['a'])
      end
    end

    {
      'a number' => %w[123 123],
      'a mapping' => ['db/schema.rb: generated', 'db/schema.rb'],
      'text holding a NUL' => ['"a\0b"', '"a\u0000b"']
    }.each do |description, (entry, shown)|
      context "with an exclude_paths entry that is #{description}" do
        before { create_file(path, ['exclude_paths:', "  - #{entry}"]) }

        it 'reports that the entry must be a path' do
          problem = /entry must be a path, not .*#{Regexp.escape(shown)}/
          expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, problem)
        end
      end
    end

    context 'with a new_speedups mode outside the known set' do
      before { create_file(path, ['new_speedups: sometimes']) }

      it 'names the file, the known modes and the value' do
        problem = 'new_speedups must be one of enable, warn, pending, disable, not "sometimes"'
        expect do
          described_class.load(path)
        end.to raise_error(Fastererer::ConfigError, "Cannot load #{path}: #{problem}")
      end
    end

    context 'with a file that is not a mapping' do
      before { create_file(path, ['- one', '- two']) }

      it 'reports that the top level must be a mapping' do
        expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, /mapping/)
      end
    end

    context 'with a speedups section that is not a mapping' do
      before { create_file(path, ['speedups:', '  - gsub_vs_tr']) }

      it 'reports that the section must be a mapping' do
        expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, /speedups/)
      end
    end

    context 'with an exclude_paths section that is not a list' do
      before { create_file(path, ['exclude_paths: tmp/*.rb']) }

      it 'reports that the section must be a list' do
        expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, /list/)
      end
    end

    context 'with an exclude_paths entry at the limit of brace combinations' do
      let(:pattern) { "{#{(1..1000).to_a.join(',')}}.rb" }

      before { create_file(path, ['exclude_paths:', "  - '#{pattern}'"]) }

      it 'keeps the entry' do
        expect(described_class.load(path)['exclude_paths']).to eq([pattern])
      end
    end

    context 'with an exclude_paths entry over the limit of brace combinations' do
      before { create_file(path, ['exclude_paths:', "  - '#{'{a,b}' * 10}.rb'"]) }

      it 'reports the limit and the entry' do
        expect do
          described_class.load(path)
        end.to raise_error(Fastererer::ConfigError, /more than 1000 brace combinations: \{a,b\}/)
      end
    end

    context 'with a path that is not a regular file' do
      before { File.symlink(File::NULL, path) }

      it 'reports that the path is not a regular file' do
        expect do
          described_class.load(path)
        end.to raise_error(Fastererer::ConfigError, "Cannot load #{path}: not a regular file")
      end
    end

    context 'with a symlink to a regular file' do
      before do
        create_file('shared.yml', ['new_speedups: enable'])
        File.symlink('shared.yml', path)
      end

      it 'loads the file it points to' do
        expect(described_class.load(path)['new_speedups']).to eq('enable')
      end
    end

    context 'with no file at the given path' do
      it 'reports that the file does not exist' do
        expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, /No such/)
      end
    end

    context 'with invalid YAML' do
      before { create_file(path, ['speedups: [unclosed']) }

      it 'reports where the syntax error is' do
        expect { described_class.load(path) }.to raise_error(Fastererer::ConfigError, /column 11/)
      end
    end

    context 'with a YAML type outside the safe set' do
      before { create_file(path, ['speedups: 2026-01-01']) }

      it 'reports the type' do
        expect do
          described_class.load(path)
        end.to raise_error(Fastererer::ConfigError, /unspecified class: Date/)
      end
    end
  end
end
