# frozen_string_literal: true

require 'yaml'
require 'pathname'
require_relative 'utf8'

module Fastererer
  class ConfigError < StandardError; end

  class Config
    FILE_NAME         = '.fastererer.yml'
    SPEEDUPS_KEY      = 'speedups'
    EXCLUDE_PATHS_KEY = 'exclude_paths'

    def ignored_speedups
      @ignored_speedups ||=
        file[SPEEDUPS_KEY].select { |_, value| value == false }.keys.map(&:to_sym)
    end

    def ignored_files
      @ignored_files ||=
        file[EXCLUDE_PATHS_KEY].flat_map { |path| Dir[path] }
    end

    def file
      return @file if defined?(@file)

      @file = load_file
    end

    def file_location
      @file_location ||= candidate_locations(Dir.pwd).find { |file| File.exist?(file) }
    end

    def nil_file
      { SPEEDUPS_KEY => {}, EXCLUDE_PATHS_KEY => [] }
    end

    private

    # Split as bytes because ascend can raise, but macOS needs the encoding back to open the path
    def candidate_locations(directory)
      Pathname(directory.b).enum_for(:ascend).map do |ancestor|
        Utf8.label(File.join(ancestor.to_s, FILE_NAME).force_encoding(directory.encoding))
      end
    end

    def load_file
      return nil_file if file_location.nil?

      # YAML.load_file returns false if the content is blank, so coerce to nil_file.
      loaded = read_yaml || nil_file
      raise_load_error('the top level must be a mapping') unless loaded.is_a?(Hash)

      loaded.merge!(nil_file) { |_k, v1, v2| v1 || v2 }
    end

    # Psych can leak a LoadError from a tag and, with an older libyaml, a SystemStackError
    def read_yaml
      YAML.load_file(file_location)
    rescue StandardError, ScriptError, SystemStackError => e
      raise_load_error(problem_in(e))
    end

    def raise_load_error(problem)
      # Converted because joining text in two encodings can raise
      raise ConfigError, "Cannot load #{Utf8.convert(file_location)}: #{Utf8.convert(problem)}"
    end

    # The file name is left out of each problem because the error already starts with it
    def problem_in(error)
      case error
      when SystemCallError then SystemCallError.new(error.errno).message
      when Psych::SyntaxError then syntax_problem_in(error)
      when Psych::BadAlias then 'aliases are not supported'
      else error.message
      end
    end

    def syntax_problem_in(error)
      description = [error.problem, error.context].compact.join(' ')
      "#{description} at line #{error.line} column #{error.column}"
    end
  end
end
