# frozen_string_literal: true

require 'pathname'
require_relative 'tool'
require_relative '../file_traverser'
require_relative '../report_document'
require_relative '../utf8'

module Fastererer
  module MCP
    class InspectionTool < Tool
      NAME = 'fastererer_inspection'
      DESCRIPTION =
        'Find slow Ruby idioms that have a faster equivalent. Takes the path of a saved file or ' \
        'a directory. Each offense has a path, a 1-based line, the rule, a message naming the ' \
        'faster idiom and a benchmark url. Suggestions can trade clarity for small gains and may ' \
        'change behavior, so weigh each one. To turn a rule off, set its rule_key to false under ' \
        'speedups in .fastererer.yml. Files that could not be read or parsed are listed under ' \
        'unparsable_files.'
      INPUT_SCHEMA = {
        properties: {
          path: {
            type: 'string',
            minLength: 1,
            description: 'File or directory, relative to the project root or absolute. ' \
                         'Prefer the files you changed or a subdirectory: "." scans the whole ' \
                         'project and can return a very large result. exclude_paths applies to ' \
                         'directories only.'
          }
        },
        required: ['path'],
        additionalProperties: false
      }.freeze

      private

      def result(path:)
        file_traverser = FileTraverser.new(project_path(path))
        check_scannable(file_traverser, path)
        report = file_traverser.report

        { **ReportDocument.new(report).to_h, 'unparsable_files' => unparsable_files(report) }
      end

      # exclude_paths matches relative paths, so any other spelling would slip past it. Split as
      # bytes because ascend can raise.
      def project_path(path)
        absolute_path = Pathname(File.absolute_path(path.b, Dir.pwd.b))
        root = absolute_path.ascend.find { |directory| File.identical?(directory, '.') }
        root ? absolute_path.relative_path_from(root).to_s : path
      end

      def check_scannable(file_traverser, path)
        raise ToolError, missing_path_message(path) if file_traverser.path_missing?
        raise ToolError, "Not a regular file or directory: #{path}" if file_traverser.special_file?
        return unless file_traverser.all_excluded?

        raise ToolError, "Every Ruby file in #{path} is excluded, so nothing was scanned. Check " \
                         'exclude_paths and the default excludes, or name a file to scan it anyway.'
      end

      def missing_path_message(path)
        "No such file or directory: #{path} (relative paths start from #{Utf8.convert(Dir.pwd)})"
      end

      def unparsable_files(report)
        report.unparsable_files.map do |file|
          { 'path' => Utf8.convert(file.file_path), 'error' => error_text(file.error_message) }
        end
      end
    end
  end
end
