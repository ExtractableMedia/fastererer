# frozen_string_literal: true

require 'json'
require_relative 'base'
require_relative '../report_document'
require_relative '../version'

module Fastererer
  module Formatters
    # Diagnostics go to stderr so stdout carries nothing but the JSON document
    class JsonFormatter < Base
      def render(report)
        output_diagnostics(report)
        out.puts escape_hash_markers(JSON.pretty_generate(document(report), ascii_only: true))
      end

      private

      def document(report)
        {
          'metadata' => { 'fastererer_version' => Fastererer::VERSION },
          **ReportDocument.new(report).to_h
        }
      end
    end
  end
end
