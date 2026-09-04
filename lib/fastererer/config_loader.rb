# frozen_string_literal: true

require 'yaml'
require_relative 'utf8'

module Fastererer
  class ConfigError < StandardError; end

  # Reads one configuration file and normalizes it into the shape the merge relies on. Used for
  # both the shipped defaults and the project file, so a hand-written config is validated too.
  class ConfigLoader
    SPEEDUPS_KEY      = 'speedups'
    EXCLUDE_PATHS_KEY = 'exclude_paths'
    NEW_SPEEDUPS_KEY  = 'new_speedups'

    def self.load(path)
      new(path).load
    end

    def initialize(path)
      @path = path
    end

    def load
      normalize(read)
    end

    private

    attr_reader :path

    def read
      loaded = read_yaml || {}
      raise_load_error('the top level must be a mapping') unless loaded.is_a?(Hash)

      loaded
    end

    # Psych can leak a LoadError from a tag and, with an older libyaml, a SystemStackError
    def read_yaml
      YAML.safe_load_file(path)
    rescue StandardError, ScriptError, SystemStackError => e
      raise_load_error(problem_in(e))
    end

    def raise_load_error(problem)
      # Converted because joining text in two encodings can raise
      raise ConfigError, "Cannot load #{Utf8.convert(path)}: #{Utf8.convert(problem)}"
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

    # A key present with no value inherits the default, so nil sections and nil entries both drop
    def normalize(loaded)
      normalized = {
        SPEEDUPS_KEY => fetch_hash(loaded, SPEEDUPS_KEY).compact,
        EXCLUDE_PATHS_KEY => fetch_array(loaded, EXCLUDE_PATHS_KEY).compact
      }
      mode = loaded[NEW_SPEEDUPS_KEY]
      mode.nil? ? normalized : normalized.merge(NEW_SPEEDUPS_KEY => mode)
    end

    def fetch_hash(loaded, key)
      fetch_typed(loaded, key, Hash, 'a mapping') || {}
    end

    def fetch_array(loaded, key)
      fetch_typed(loaded, key, Array, 'a list') || []
    end

    def fetch_typed(loaded, key, type, shape)
      value = loaded[key]
      return if value.nil?
      return value if value.is_a?(type)

      raise_load_error("#{key} must be #{shape}, not #{value.class}")
    end
  end
end
