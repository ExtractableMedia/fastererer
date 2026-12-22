# frozen_string_literal: true

require 'spec_helper'
require 'mcp'
require 'fastererer/mcp/list_checks_tool'

describe Fastererer::MCP::ListChecksTool do
  include FileHelper

  subject(:tool) { described_class.new }

  include_context 'isolated environment'

  let(:response) { tool.call }
  let(:checks) { response.structured_content }

  describe '#to_sdk_tool' do
    it 'takes no arguments', :aggregate_failures do
      sdk_tool = tool.to_sdk_tool
      expect(sdk_tool.name_value).to eq('fastererer_list_checks')
      expect(sdk_tool.to_h[:inputSchema]).to include(properties: {}, additionalProperties: false)
      expect(sdk_tool.to_h[:inputSchema]).not_to include(:required)
      expect(sdk_tool.call(server_context: nil).structured_content).to eq(checks)
    end
  end

  describe '#call' do
    context 'with no project configuration' do
      include_context 'with no shipped speedup held back'

      it 'lists every check as enabled', :aggregate_failures do
        expect(checks.keys).to eq(Fastererer::RuleCatalog.all.keys)
        expect(checks.values).to all(include('enabled' => true))
      end

      it 'describes each check' do
        explanation = Fastererer::Explanation.for(:gsub_vs_tr)
        expect(checks['gsub_vs_tr']).to eq(
          'rule' => 'Performance/GsubVsTr', 'enabled' => true, 'held_back' => false,
          'description' => explanation.description, 'url' => explanation.url
        )
      end
    end

    context 'when the project turns a speedup off' do
      before { create_file('.fastererer.yml', ['speedups:', '  gsub_vs_tr: false']) }

      it 'lists it as disabled but not held back' do
        expect(checks['gsub_vs_tr']).to include('enabled' => false, 'held_back' => false)
      end
    end

    context 'with a held-back speedup' do
      include_context 'with a shipped speedup held back'

      it 'lists it as held back' do
        expect(checks['gsub_vs_tr']).to include('enabled' => false, 'held_back' => true)
      end
    end

    context 'when the configuration changes between calls' do
      include_context 'with no shipped speedup held back'

      it 'reads it again' do
        tool.call
        create_file('.fastererer.yml', ['speedups:', '  gsub_vs_tr: false'])
        expect(checks['gsub_vs_tr']).to include('enabled' => false)
      end
    end

    context 'with a broken configuration' do
      before { create_file('.fastererer.yml', 'speedups: nope') }

      it 'returns the configuration error', :aggregate_failures do
        expect(response).to be_error
        expect(response.content.first[:text]).to include('speedups must be a mapping')
      end
    end

    context 'with a configuration key that holds control characters' do
      before { create_file('.fastererer.yml', '"a\e\u202Eb": 1') }

      it 'escapes them in the error' do
        expect(response.content.first[:text]).to include("unknown setting 'a\\x1B\\u202Eb'")
      end
    end
  end
end
