# frozen_string_literal: true

require 'spec_helper'
require 'mcp'
require 'fastererer/mcp/server'

describe Fastererer::MCP::Server do
  describe '.start' do
    let(:transport) { instance_double(MCP::Server::Transports::StdioTransport, open: nil) }

    before do
      allow(MCP::Server::Transports::StdioTransport).to receive(:new).and_return(transport)
    end

    after { MCP.configuration.exception_reporter = nil }

    it 'serves both tools over stdio', :aggregate_failures do
      described_class.start
      tools = %w[fastererer_inspection fastererer_list_checks]
      server = having_attributes(name: 'fastererer', tools: include(*tools))
      expect(MCP::Server::Transports::StdioTransport).to have_received(:new).with(server)
      expect(transport).to have_received(:open)
    end

    it 'reports an unexpected error to stderr, escaped and with its origin' do
      described_class.start
      error = NoMethodError.new("boom\e").tap { |raised| raised.set_backtrace(['scanner.rb:1']) }
      log_line = "fastererer: NoMethodError: boom\\x1B (scanner.rb:1)\n"
      expect { MCP.configuration.exception_reporter.call(error, {}) }.to output(log_line).to_stderr
    end

    context 'without a new enough mcp gem' do
      before { stub_const("#{described_class}::SDK_REQUIREMENT", '>= 9999') }

      it 'says how to get one' do
        expect do
          described_class.start
        end.to raise_error(Fastererer::UsageError, /needs the mcp gem, version >= 9999/)
      end
    end
  end
end
