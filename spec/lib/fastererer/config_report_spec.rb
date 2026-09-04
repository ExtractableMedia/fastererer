# frozen_string_literal: true

require 'spec_helper'

describe Fastererer::ConfigReport do
  include FileHelper

  include_context 'isolated environment'

  let(:out) { StringIO.new }
  let(:config_name) { Fastererer::Config::FILE_NAME }

  describe '#render' do
    context 'with no project config file' do
      before { render }

      it 'says so in the header rather than naming a path' do
        expect(out.string).to include('Project config: none')
      end

      it 'names the shipped defaults file' do
        expect(out.string).to start_with("Defaults:       #{Fastererer::DefaultConfig::PATH}\n")
      end

      it 'attributes the new speedups mode to the defaults' do
        expect(out.string).to match(/New speedups:\s+warn \(default\)/)
      end

      it 'lists every speedup in alphabetical order' do
        names = out.string[/^Speedups\n(.+?)\n\n/m, 1].lines.map { |line| line.split.first }
        expect(names).to eq(Fastererer::RuleCatalog.all.keys.sort)
      end

      it 'attributes every speedup and exclude path to the defaults', :aggregate_failures do
        expect(out.string).to match(/gsub_vs_tr\s+enabled\s+default/)
        expect(out.string).to match(%r{vendor/\*\*/\*\.rb\s+default})
        expect(out.string).not_to match(/\sproject$/)
      end
    end

    context 'with a speedup the project switches off' do
      before do
        create_file(config_name, ['speedups:', '  gsub_vs_tr: false'])
        render
      end

      it 'shows it as disabled and sourced from the project' do
        expect(out.string).to match(/gsub_vs_tr\s+disabled\s+project/)
      end

      it 'still attributes the untouched speedups to the defaults' do
        expect(out.string).to match(/sort_vs_sort_by\s+enabled\s+default/)
      end
    end

    context 'with a speedup held back' do
      before do
        create_file(config_name, ['speedups:', '  gsub_vs_tr: pending'])
        render
      end

      it 'distinguishes held back from disabled' do
        expect(out.string).to match(/gsub_vs_tr\s+held back\s+project/)
      end
    end

    context 'with a pending speedup and new_speedups set to enable' do
      before do
        create_file(config_name, ['speedups:', '  gsub_vs_tr: pending', 'new_speedups: enable'])
        render
      end

      it 'shows it as enabled, because nothing is being held back' do
        expect(out.string).to match(/gsub_vs_tr\s+enabled\s+project/)
      end
    end

    context 'with a pending speedup and new_speedups set to disable' do
      before do
        create_file(config_name, ['speedups:', '  gsub_vs_tr: pending', 'new_speedups: disable'])
        render
      end

      it 'shows it as disabled, because nothing is waiting on a decision' do
        expect(out.string).to match(/gsub_vs_tr\s+disabled\s+project/)
      end
    end

    context 'with a speedup the project restates as on' do
      before do
        create_file(config_name, ['speedups:', '  gsub_vs_tr: true'])
        render
      end

      it 'attributes it to the project' do
        expect(out.string).to match(/gsub_vs_tr\s+enabled\s+project/)
      end
    end

    context 'with a speedup the shipped defaults hold back' do
      include_context 'with a shipped speedup held back'

      it 'shows it as held back and sourced from the defaults' do
        render
        expect(out.string).to match(/gsub_vs_tr\s+held back\s+default/)
      end

      { 'enable' => 'enabled', 'disable' => 'disabled' }.each do |mode, state|
        it "shows it as #{state} by the project when the project sets #{mode}" do
          create_file(config_name, "new_speedups: #{mode}")
          render
          expect(out.string).to match(/gsub_vs_tr\s+#{state}\s+project/)
        end
      end
    end

    context 'with new_speedups written as its synonym' do
      it 'prints the mode in effect' do
        create_file(config_name, 'new_speedups: pending')
        render
        expect(out.string).to match(/New speedups:\s+warn \(project\)/)
      end
    end

    context 'with a project exclude path and mode' do
      before do
        create_file(config_name, ['exclude_paths:', "  - 'db/schema.rb'", 'new_speedups: disable'])
        render
      end

      it 'attributes the added path to the project' do
        expect(out.string).to match(%r{db/schema\.rb\s+project})
      end

      it 'keeps the shipped paths attributed to the defaults' do
        expect(out.string).to match(%r{tmp/\*\*/\*\.rb\s+default})
      end

      it 'attributes the mode to the project' do
        expect(out.string).to match(/New speedups:\s+disable \(project\)/)
      end
    end

    context 'with a config file in a directory with an unprintable name' do
      it 'prints the location escaped' do
        create_file("a\eb/#{config_name}", '')
        Dir.chdir("a\eb") { render }
        expect(out.string).to include("a\\x1Bb/#{config_name}\n")
      end
    end

    context 'with an exclude path that a CI log would act on' do
      before do
        create_file(config_name, ['exclude_paths:', "  - '##[error]a'"])
        render
      end

      it 'prints it escaped and keeps the columns aligned' do
        escaped_path = '\x23#[error]a'.ljust(described_class::KEY_WIDTH)
        expect(out.string).to include("  #{escaped_path} project")
      end
    end

    context 'with an exclude path wider than its column' do
      let(:path) { 'app/javascript/components/generated/**/*.rb' }

      it 'keeps a gap before the source' do
        create_file(config_name, ['exclude_paths:', "  - '#{path}'"])
        render
        expect(out.string).to include("  #{path} project\n")
      end
    end
  end

  private

  def render
    described_class.new(config: Fastererer::Config.new, out:).render
  end
end
