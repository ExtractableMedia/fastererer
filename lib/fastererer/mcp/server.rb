# frozen_string_literal: true

require_relative 'inspection_tool'
require_relative 'list_checks_tool'
require_relative '../sanitizer'
require_relative '../usage_error'
require_relative '../version'

module Fastererer
  module MCP
    module Server
      extend Sanitizer

      SDK_REQUIREMENT = '~> 1.0'
      TOOLS = [InspectionTool, ListChecksTool].freeze

      def self.start
        load_sdk
        ::MCP.configuration.exception_reporter = method(:report_exception)
        ::MCP::Server::Transports::StdioTransport.new(build).open
      end

      def self.build
        ::MCP::Server.new(
          name: 'fastererer',
          version: VERSION,
          tools: TOOLS.map { |tool| tool.new.to_sdk_tool }
        )
      end

      # The client sees only "Internal error", and stdout carries the protocol
      def self.report_exception(error, _context)
        origin = Array(error.backtrace).first
        warn "fastererer: #{sanitize("#{error.class}: #{error.message} (#{origin})")}"
      end

      # The gemspec cannot declare an optional dependency, so the version is checked here
      def self.load_sdk
        gem 'mcp', SDK_REQUIREMENT
        require 'mcp'
      rescue Gem::LoadError
        raise UsageError, "--mcp needs the mcp gem, version #{SDK_REQUIREMENT}. Add " \
                          "`gem 'mcp', '#{SDK_REQUIREMENT}'` to your Gemfile, or run " \
                          "`gem install mcp -v '#{SDK_REQUIREMENT}'` if you do not use Bundler."
      end
    end
  end
end
