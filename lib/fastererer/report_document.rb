# frozen_string_literal: true

module Fastererer
  # Public in both --format=json and the MCP inspection tool, so renaming a key breaks users of each
  class ReportDocument
    def initialize(report)
      @report = report
    end

    def to_h
      { 'summary' => summary, 'offenses' => offenses }
    end

    private

    attr_reader :report

    def summary
      {
        'offense_count' => report.offenses_detected_count,
        'inspected_file_count' => report.files_inspected_count,
        'unparsable_file_count' => report.unparsable_files.count
      }
    end

    def offenses
      sorted_findings.map do |finding|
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

    def sorted_findings
      report.findings.sort_by { |finding| [finding.path, finding.line, finding.rule_key] }
    end
  end
end
