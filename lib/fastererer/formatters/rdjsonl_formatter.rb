# frozen_string_literal: true

require 'json'
require_relative 'base'

module Fastererer
  module Formatters
    # Shape is pinned to reviewdog's Diagnostic schema: WARNING severity, start-only range
    # code.value is the rule key, not the display name — the reader pastes it into .fastererer.yml
    class RdjsonlFormatter < Base
      SEVERITY = 'WARNING'
      private_constant :SEVERITY

      def render(report)
        output_diagnostics(report)
        report.findings.each do |finding|
          out.puts escape_hash_markers(JSON.generate(diagnostic(finding), ascii_only: true))
        end
      end

      private

      def diagnostic(finding)
        {
          'message' => finding.description,
          'location' => {
            'path' => finding.path,
            'range' => { 'start' => { 'line' => finding.line } }
          },
          'severity' => SEVERITY,
          'code' => { 'value' => finding.rule_key, 'url' => finding.url }
        }
      end
    end
  end
end
