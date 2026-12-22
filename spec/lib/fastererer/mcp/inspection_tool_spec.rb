# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'timeout'
require 'mcp'
require 'fastererer/mcp/inspection_tool'

describe Fastererer::MCP::InspectionTool do
  include FileHelper

  subject(:tool) { described_class.new }

  include_context 'isolated environment'
  include_context 'with no shipped speedup held back'

  let(:response) { tool.call(path:) }
  let(:content) { response.structured_content }
  let(:error_message) { response.content.first[:text] }

  describe '#to_sdk_tool' do
    let(:sdk_tool) { tool.to_sdk_tool }

    it 'requires a path and takes nothing else', :aggregate_failures do
      input_schema = sdk_tool.to_h[:inputSchema]
      expect(input_schema).to include(required: ['path'], additionalProperties: false)
      expect(input_schema[:properties][:path]).to include(minLength: 1)
    end

    it 'is a read-only tool', :aggregate_failures do
      definition = sdk_tool.to_h
      expect(definition[:name]).to eq('fastererer_inspection')
      expect(definition[:annotations]).to include(readOnlyHint: true, destructiveHint: false)
      expect(definition[:annotations]).to include(idempotentHint: true, openWorldHint: false)
    end

    it 'inspects the path it is called with, ignoring the server context' do
      create_file('user.rb', '[].shuffle.first')
      sdk_response = sdk_tool.call(path: 'user.rb', server_context: nil)
      expect(sdk_response.structured_content['summary']).to include('offense_count' => 1)
    end
  end

  describe '#call' do
    context 'with a file that has an offense' do
      let(:path) { 'user.rb' }

      before { create_file('user.rb', ['[].sample', '[].shuffle.first']) }

      it 'reports the offense in the shape of the JSON format', :aggregate_failures do
        expect(response).not_to be_error
        rows = content['offenses'].map { |row| row.values_at('path', 'line', 'rule', 'rule_key') }
        shuffle = ['user.rb', 2, 'Performance/ShuffleFirstVsSample', 'shuffle_first_vs_sample']
        expect(rows).to eq([shuffle])
      end

      it 'repeats the result as JSON text for clients that read only text' do
        expect(JSON.parse(response.content.first[:text])).to eq(content)
      end

      it 'writes nothing to stdout, which carries the protocol' do
        expect { response }.not_to output.to_stdout
      end
    end

    context 'when the file changes between calls' do
      before { create_file('user.rb', '[].shuffle.first') }

      it 'reads it again' do
        tool.call(path: 'user.rb')
        create_file('user.rb', '[].sample')
        expect(tool.call(path: 'user.rb').structured_content['offenses']).to be_empty
      end
    end

    context 'when the configuration turns the speedup off' do
      let(:path) { 'user.rb' }

      before do
        create_file('user.rb', '[].shuffle.first')
        create_file('.fastererer.yml', ['speedups:', '  shuffle_first_vs_sample: false'])
      end

      it 'reports no offense' do
        expect(content['offenses']).to be_empty
      end
    end

    context 'with a project that has an excluded directory' do
      before do
        create_file('app/user.rb', '[].shuffle.first')
        create_file('vendor/gem.rb', '[].shuffle.first')
      end

      it 'skips the excluded files' do
        offenses = tool.call(path: '.').structured_content['offenses']
        expect(offenses).to contain_exactly(include('path' => 'app/user.rb'))
      end

      it 'skips them for an absolute path too, reporting relative paths' do
        offenses = tool.call(path: Dir.pwd).structured_content['offenses']
        expect(offenses).to contain_exactly(include('path' => 'app/user.rb'))
      end

      it 'inspects an excluded file that is named' do
        offenses = tool.call(path: 'vendor/gem.rb').structured_content['offenses']
        expect(offenses).to contain_exactly(include('path' => 'vendor/gem.rb'))
      end
    end

    context 'with another spelling of the project directory' do
      let(:link) { "#{Dir.pwd}-link" }

      before do
        create_file('app/user.rb', '[].shuffle.first')
        create_file('vendor/gem.rb', '[].shuffle.first')
        File.symlink(Dir.pwd, link)
      end

      after { File.unlink(link) }

      it 'skips the excluded files for a path through a symlink' do
        offenses = tool.call(path: link).structured_content['offenses']
        expect(offenses).to contain_exactly(include('path' => 'app/user.rb'))
      end

      it 'skips them for a relative path that leaves the project and returns' do
        offenses = tool.call(path: "../#{File.basename(Dir.pwd)}").structured_content['offenses']
        expect(offenses).to contain_exactly(include('path' => 'app/user.rb'))
      end
    end

    context 'with a directory whose files are all excluded' do
      let(:path) { 'vendor' }

      before { create_file('vendor/gem.rb', '[].shuffle.first') }

      it 'returns an error instead of a clean result', :aggregate_failures do
        expect(response).to be_error
        expect(error_message).to include('Every Ruby file in vendor is excluded')
      end
    end

    context 'with an absolute path outside the project' do
      let!(:path) { File.join(Dir.pwd, 'other/user.rb') }

      before { create_file('other/user.rb', '[].shuffle.first') }

      it 'reports the path as given' do
        FileUtils.makedirs('project')
        Dir.chdir('project') { response }
        expect(content['offenses']).to contain_exactly(include('path' => path))
      end
    end

    context 'with a path that does not exist' do
      let(:path) { 'nope.rb' }

      it 'returns an error naming it', :aggregate_failures do
        not_found = "No such file or directory: nope.rb (relative paths start from #{Dir.pwd})"
        expect(response).to be_error
        expect(error_message).to eq(not_found)
      end
    end

    context 'with a named pipe' do
      let(:path) { 'pipe.rb' }

      before { File.mkfifo('pipe.rb') }

      it 'returns an error instead of waiting for a writer', :aggregate_failures do
        Timeout.timeout(5) { response }
        expect(response).to be_error
        expect(error_message).to eq('Not a regular file or directory: pipe.rb')
      end
    end

    context 'with a file that cannot be parsed' do
      let(:path) { 'bad.rb' }

      before { create_file('bad.rb', '[]*/sa*()') }

      it 'names the file and the problem', :aggregate_failures do
        bad_file = { 'path' => 'bad.rb', 'error' => include('unterminated regexp') }
        expect(content['summary']).to include('unparsable_file_count' => 1)
        expect(content['unparsable_files']).to contain_exactly(bad_file)
      end
    end

    context 'with a file name that is not valid UTF-8' do
      let(:path) { '.' }

      before do
        allow(Dir).to receive(:glob).and_call_original
        allow(Dir).to receive(:glob).with('**/*.rb', base: '.').and_return(["a\xFF.rb"])
      end

      it 'replaces the invalid bytes, which JSON cannot carry' do
        readable_file = { 'path' => "a\uFFFD.rb", 'error' => include("a\uFFFD.rb") }
        expect(content['unparsable_files']).to contain_exactly(readable_file)
      end
    end

    context 'with a parse error that quotes control characters or a very long pattern' do
      let(:path) { 'bad.rb' }
      let(:error) { content['unparsable_files'].first['error'] }

      it 'escapes the control characters' do
        create_file('bad.rb', "/[z-a]\u202E/")
        expect(error).to include('/[z-a]\\u202E/')
      end

      it 'cuts the message short' do
        create_file('bad.rb', "/[z-a]#{'a' * 1000}/")
        expect(error).to end_with('aaa…').and have_attributes(length: 501)
      end
    end

    context 'with a broken configuration' do
      let(:path) { 'user.rb' }

      before do
        create_file('user.rb', '[].shuffle.first')
        create_file('.fastererer.yml', 'speedups: nope')
      end

      it 'returns the configuration error', :aggregate_failures do
        expect(response).to be_error
        expect(error_message).to include('speedups must be a mapping')
      end
    end
  end
end
