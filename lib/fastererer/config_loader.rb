# frozen_string_literal: true

require 'yaml'
require_relative 'brace_pattern'
require_relative 'rule_catalog'
require_relative 'utf8'

module Fastererer
  class ConfigError < StandardError; end

  # Reads the shipped defaults too, so both files reach the merge in the same shape
  class ConfigLoader
    SPEEDUPS_KEY      = 'speedups'
    EXCLUDE_PATHS_KEY = 'exclude_paths'
    NEW_SPEEDUPS_KEY  = 'new_speedups'
    SETTINGS          = [SPEEDUPS_KEY, EXCLUDE_PATHS_KEY, NEW_SPEEDUPS_KEY].freeze
    MAX_COMBINATIONS  = 1000
    PENDING           = 'pending'

    # `pending` is accepted as a synonym for `warn`, for anyone arriving from RuboCop's NewCops
    MODES = { 'enable' => :enable, 'warn' => :warn, PENDING => :warn, 'disable' => :disable }.freeze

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
      raise_load_error('not a regular file') if special_file?

      loaded = read_yaml || {}
      raise_load_error('the top level must be a mapping') unless loaded.is_a?(Hash)

      loaded.transform_keys(&:to_s).tap { |settings| check_names(settings, SETTINGS, 'setting') }
    end

    # A missing file and a directory are left to the read, which names either problem itself
    def special_file?
      File.exist?(path) && !File.file?(path) && !File.directory?(path)
    end

    # Psych can leak a LoadError from a tag and, with an older libyaml, a SystemStackError
    def read_yaml
      YAML.safe_load_file(path, permitted_classes: [Symbol])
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
      {
        SPEEDUPS_KEY => fetch_speedups(loaded),
        EXCLUDE_PATHS_KEY => fetch_exclude_paths(loaded),
        NEW_SPEEDUPS_KEY => fetch_mode(loaded)
      }.compact
    end

    def fetch_speedups(loaded)
      speedups = fetch_hash(loaded, SPEEDUPS_KEY).transform_keys(&:to_s)
      check_names(speedups, RuleCatalog.all.keys, 'speedup')
      speedups.compact.each { |name, value| check_speedup(name, value) }
    end

    def check_names(entries, known, kind)
      unknown = (entries.keys - known).map { |name| "'#{Utf8.convert(name)}'" }
      raise_load_error("unknown #{kind} #{unknown.join(', ')}") if unknown.any?
    end

    def check_speedup(name, value)
      return if [true, false, PENDING].include?(value)

      raise_load_error("#{name} must be true, false or #{PENDING}, not #{value.inspect}")
    end

    def fetch_exclude_paths(loaded)
      fetch_array(loaded, EXCLUDE_PATHS_KEY).compact.each { |pattern| check_pattern(pattern) }
    end

    def check_pattern(pattern)
      unless pattern.is_a?(String) && !pattern.include?("\0")
        raise_load_error("an #{EXCLUDE_PATHS_KEY} entry must be a path, not #{pattern.inspect}")
      end
      return if BracePattern.combinations(pattern) <= MAX_COMBINATIONS

      raise_load_error("an #{EXCLUDE_PATHS_KEY} entry has more than #{MAX_COMBINATIONS} " \
                       "brace combinations: #{pattern}")
    end

    def fetch_mode(loaded)
      mode = loaded[NEW_SPEEDUPS_KEY]
      return mode if mode.nil? || MODES.key?(mode)

      raise_load_error("#{NEW_SPEEDUPS_KEY} must be one of #{MODES.keys.join(', ')}, " \
                       "not #{mode.inspect}")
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
