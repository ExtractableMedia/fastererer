# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

describe Fastererer::Installer do
  include FileHelper

  include_context 'isolated environment'

  let(:out) { StringIO.new }
  let(:err) { StringIO.new }
  let(:force) { false }
  let(:installer) { described_class.new(out:, err:, force:) }
  let(:config_name) { Fastererer::Config::FILE_NAME }

  describe '#call' do
    context 'when no config file exists' do
      it 'writes the stub into the working directory' do
        installer.call
        expect(File).to exist(config_name)
      end

      it 'writes a stub that parses as YAML' do
        installer.call
        expect(YAML.safe_load_file(config_name)).to eq('new_speedups' => 'enable')
      end

      it 'writes a stub that changes nothing but the new speedups mode' do
        installer.call
        expect(Fastererer::Config.new.file).to eq(defaults_with_new_speedups('enable'))
      end

      it 'names the written file on the output stream' do
        installer.call
        expect(out.string).to include(config_name)
      end

      it 'prints no notice' do
        installer.call
        expect(err.string).to be_empty
      end
    end

    context 'when the sample settings in the stub are uncommented' do
      let(:setting) { /^# (?=speedups:|exclude_paths:|  \w+: false$|  - )/ }

      before { create_file(config_name, described_class::STUB.gsub(setting, '')) }

      it 'loads them all', :aggregate_failures do
        project_config = Fastererer::Config.new.project_config
        expect(project_config['speedups'].values).to eq([false, false])
        expect(project_config['exclude_paths']).to eq(['db/schema.rb'])
      end
    end

    context 'when a parent directory has a config file' do
      before do
        create_file("a\eb/#{config_name}")
        Dir.mkdir("a\eb/app")
        Dir.chdir("a\eb/app") { installer.call }
      end

      it 'writes the file' do
        expect(File).to exist("a\eb/app/#{config_name}")
      end

      it 'says which config no longer applies' do
        expect(err.string).to eq(<<~NOTICE)
          fastererer: runs from this directory no longer use '#{Dir.pwd}/a\\x1Bb/#{config_name}'.
          Its settings are not inherited, so copy over any you want to keep.
        NOTICE
      end
    end

    context 'when force replaces a config that already hid the one above it' do
      let(:force) { true }

      before do
        create_file(config_name)
        create_file("app/#{config_name}")
        Dir.chdir('app') { installer.call }
      end

      it 'prints no notice' do
        expect(err.string).to be_empty
      end
    end

    context 'when a config file already exists' do
      before { create_file(config_name, 'speedups:') }

      it 'refuses and leaves the existing content untouched', :aggregate_failures do
        expect { installer.call }.to raise_error(Fastererer::InstallError, /already exists/)
        expect(File.read(config_name)).to eq("speedups:\n")
      end
    end

    context 'when no config file exists and force is set' do
      let(:force) { true }

      it 'writes the stub' do
        installer.call
        expect(File).to exist(config_name)
      end
    end

    context 'when a config file exists and force is set' do
      let(:force) { true }

      before { create_file(config_name, "speedups:\n#{'# padding' * 500}") }

      it 'replaces the existing content with the stub' do
        installer.call
        expect(File.read(config_name, encoding: 'UTF-8')).to eq(described_class::STUB)
      end
    end

    context 'when the config is a link to a missing file' do
      before { File.symlink('elsewhere.yml', config_name) }

      it 'refuses instead of creating the missing file', :aggregate_failures do
        expect { installer.call }.to raise_error(Fastererer::InstallError, /already exists/)
        expect(File).not_to exist('elsewhere.yml')
      end
    end

    context 'when the config is a link to a missing file and force is set' do
      let(:force) { true }

      before { File.symlink('elsewhere.yml', config_name) }

      it 'replaces the link without creating the missing file', :aggregate_failures do
        installer.call
        expect(File).not_to be_symlink(config_name)
        expect(File).not_to exist('elsewhere.yml')
      end
    end

    context 'when the config is a link to an existing file and force is set' do
      let(:force) { true }

      before do
        create_file('shared.yml', 'speedups:')
        File.symlink('shared.yml', config_name)
        installer.call
      end

      it 'leaves the linked file untouched' do
        expect(File.read('shared.yml')).to eq("speedups:\n")
      end

      it 'replaces the link with a regular file', :aggregate_failures do
        expect(File).not_to be_symlink(config_name)
        expect(YAML.safe_load_file(config_name)).to eq('new_speedups' => 'enable')
      end
    end

    context 'when the file cannot be written' do
      let(:force) { true }

      before { Dir.mkdir(config_name) }

      it 'names the file and the reason' do
        message = "Cannot write #{File.expand_path(config_name)}: Is a directory"
        expect { installer.call }.to raise_error(Fastererer::InstallError, message)
      end
    end

    context 'when the directory name is unprintable' do
      it 'escapes it in the confirmation' do
        Dir.mkdir("a\eb")
        Dir.chdir("a\eb") { installer.call }
        expect(out.string).to end_with("/a\\x1Bb/#{config_name}\n")
      end
    end
  end

  private

  def defaults_with_new_speedups(mode)
    Fastererer::DefaultConfig.load.merge(Fastererer::Config::NEW_SPEEDUPS_KEY => mode)
  end
end
