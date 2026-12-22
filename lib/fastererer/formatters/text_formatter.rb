# frozen_string_literal: true

require_relative 'base'
require_relative '../painter'
require_relative 'text_statistics'
require_relative '../explanation'

module Fastererer
  module Formatters
    class TextFormatter < Base
      def render(report)
        output_offenses(report)
        output_diagnostics(report)
        output_statistics(report)
      end

      def output_error(error)
        err.puts Painter.paint(sanitize(error.message), :red, stream: err)
      end

      private

      def output_offenses(report)
        report.findings.group_by(&:path).each_value do |path_findings|
          path_findings.group_by(&:rule_name).each_value { |group| output_group(group) }
          out.puts
        end
      end

      def output_group(group)
        group.each do |finding|
          location = Painter.paint(sanitize("#{finding.path}:#{finding.line}"), :red, stream: out)
          out.puts "#{location}: #{severity}: #{Explanation.format_line(finding)}"
        end
      end

      def output_diagnostics(report)
        output_missing_path(report)
        output_parse_errors(report)
      end

      def output_missing_path(report)
        return unless report.missing_path

        message = "No such file or directory - #{sanitize(report.missing_path)}"
        err.puts Painter.paint(message, :red, stream: err)
      end

      def output_parse_errors(report)
        return if report.unparsable_files.none?

        err.puts 'Fastererer was unable to process some files. Unprocessable files were:'
        err.puts '-----------------------------------------------------'
        report.unparsable_files.each { |unparsable_file| err.puts sanitize(unparsable_file.to_s) }
        err.puts
      end

      def output_statistics(report)
        out.puts TextStatistics.new(report, stream: out)
      end

      def severity
        @severity ||= Painter.paint('W', :magenta, stream: out)
      end
    end
  end
end
