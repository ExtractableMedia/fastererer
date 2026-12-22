# frozen_string_literal: true

require 'json'
require_relative 'base'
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
          'summary' => summary(report),
          'offenses' => offenses(report)
        }
      end

      def summary(report)
        {
          'offense_count' => report.offenses_detected_count,
          'inspected_file_count' => report.files_inspected_count,
          'unparsable_file_count' => report.unparsable_files.count
        }
      end

      def offenses(report)
        sorted_findings(report).map do |finding|
          {
            'path' => finding.path,
            'line' => finding.line,
            'rule' => finding.rule_name,
            'rule_key' => finding.rule_key,
            'message' => finding.description,
            'url' => finding.url
          }
        end
      end

      def sorted_findings(report)
        report.findings.sort_by { |finding| [finding.path, finding.line, finding.rule_key] }
      end
    end
  end
end
