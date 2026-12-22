# frozen_string_literal: true

require 'json'
require_relative '../config_loader'
require_relative '../sanitizer'

module Fastererer
  module MCP
    class ToolError < StandardError; end

    # Subclasses define NAME, DESCRIPTION, INPUT_SCHEMA and a private #result returning a Hash
    class Tool
      include Sanitizer

      ANNOTATIONS = {
        read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false
      }.freeze
      MAX_ERROR_LENGTH = 500

      def to_sdk_tool
        tool = self

        ::MCP::Tool.define(
          name: self.class::NAME,
          description: self.class::DESCRIPTION,
          input_schema: self.class::INPUT_SCHEMA,
          annotations: ANNOTATIONS
        ) { |**arguments| tool.call(**arguments.except(:server_context)) }
      end

      def call(**)
        structured_content = result(**)
        json = JSON.generate(structured_content, ascii_only: true)
        ::MCP::Tool::Response.new(text(json), structured_content:)
      rescue ConfigError, ToolError => e
        ::MCP::Tool::Response.new(text(error_text(e.message)), error: true)
      end

      private

      # A message can quote scanned content, so it is escaped and kept short
      def error_text(message)
        escaped = sanitize(message)
        escaped.length > MAX_ERROR_LENGTH ? "#{escaped[0, MAX_ERROR_LENGTH]}…" : escaped
      end

      def text(content)
        [{ type: 'text', text: content }]
      end
    end
  end
end
