# frozen_string_literal: true

require_relative 'usage_error'

module Fastererer
  module McpCommand
    def self.run(options)
      if options[:path] || options[:format]
        raise UsageError, '--mcp takes no path or --format. The client names a path in each call.'
      end

      require_relative 'mcp/server'
      MCP::Server.start
    end
  end
end
