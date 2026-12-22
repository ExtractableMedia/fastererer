# frozen_string_literal: true

require 'pathname'
require 'English'

require_relative 'analyzer'
require_relative 'config'
require_relative 'finding'
require_relative 'report'
require_relative 'utf8'
require_relative 'formatters/text_formatter'

module Fastererer
  class FileTraverser
    CONFIG_FILE_NAME = Config::FILE_NAME

    attr_reader :config, :parse_error_paths

    def initialize(path, formatter: Formatters::TextFormatter.new)
      @path = Pathname(Utf8.label(path || '.'))
      @parse_error_paths = []
      @config = Config.new
      @formatter = formatter
      @findings = []
    end

    def traverse
      @formatter.render(report)
    end

    def report
      @report ||= build_report
    end

    def offenses_found?
      findings.any?
    end

    def path_missing?
      return @path_missing if defined?(@path_missing)

      @path_missing = !@path.exist?
    end

    def special_file?(path = @path)
      File.exist?(path) && !File.file?(path) && !File.directory?(path)
    end

    # A file named on the command line is scanned even when exclude_paths matches it
    def scannable_files
      @scannable_files ||= @path.directory? ? all_files - ignored_files : all_files
    end

    def all_excluded?
      scannable_files.empty? && all_files.any?
    end

    private

    attr_reader :findings

    def build_report
      scan_files

      Report.new(
        findings:,
        files_inspected_count: scannable_files.count,
        unparsable_files: parse_error_paths,
        missing_path: (@path.to_s if path_missing?)
      )
    end

    def scan_files
      scannable_files.each { |ruby_file| scan_file(ruby_file) }
    end

    # Reading a pipe or device can block forever, or consume the MCP server's own input
    def scan_file(path)
      return skip_special_file(path) if @path.directory? && special_file?(path)

      analyzer = Analyzer.new(path)
      analyzer.scan
    rescue Fastererer::ParseError, SystemCallError, SystemStackError, EncodingError => e
      parse_error_paths.push(ErrorData.new(path, e.class, e.message))
    else
      collect_findings(analyzer)
    end

    def skip_special_file(path)
      parse_error_paths.push(ErrorData.new(path, IOError, 'not a regular file'))
    end

    def collect_findings(analyzer)
      reported_offenses(analyzer).each do |offense|
        findings.push(Finding.from(offense, analyzer.file_path))
      end
    end

    def reported_offenses(analyzer)
      ignored = ignored_speedups
      analyzer.errors.reject { |offense| ignored.include?(offense.name) }
    end

    def all_files
      @all_files ||= find_files
    end

    def find_files
      return [] if path_missing?
      return [named_file] unless @path.directory?

      # base: takes the directory literally; interpolating it would read [ ] { } * ? as pattern
      Dir.glob('**/*.rb', base: @path.to_s).map { |relative_path| clean_path(relative_path) }
    end

    # Keeps "..", because dropping it after a symlink would name another file
    def named_file
      path = @path.to_s
      Pathname(path.b).cleanpath(true).to_s.force_encoding(path.encoding)
    end

    # Joined as bytes because cleanpath raises on a file name that is not valid UTF-8
    def clean_path(relative_path)
      directory = @path.to_s
      encoding = Encoding.compatible?(directory, relative_path) || directory.encoding
      joined_path = File.join(directory.b, relative_path.b)
      Pathname(joined_path).cleanpath.to_s.force_encoding(encoding)
    end

    def ignored_speedups
      config.ignored_speedups
    end

    def ignored_files
      config.ignored_files
    end
  end

  ErrorData = Struct.new(:file_path, :error_class, :error_message) do
    def to_s
      to_a.map { |part| Utf8.convert(part) }.join(' - ')
    end
  end
end
