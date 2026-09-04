# frozen_string_literal: true

require_relative 'config'
require_relative 'sanitizer'

module Fastererer
  # Deliberately not valid YAML, so nobody pastes the whole list back into .fastererer.yml
  class ConfigReport
    include Sanitizer

    HELD_BACK = 'held back'
    KEY_WIDTH = 35
    STATE_WIDTH = 13

    def initialize(config:, out: $stdout)
      @config = config
      @out = out
    end

    def render
      out.puts(header)
      out.puts("\nSpeedups")
      speedup_rows.each { |row| out.puts(row) }
      out.puts("\nExclude paths")
      exclude_rows.each { |row| out.puts(row) }
    end

    private

    attr_reader :config, :out

    def header
      [
        "Defaults:       #{sanitize(DefaultConfig::PATH)}",
        "Project config: #{project_location}",
        "New speedups:   #{config.new_speedups_mode} (#{source_of_mode})"
      ]
    end

    def project_location
      location = config.file_location
      location ? sanitize(location) : 'none — using the shipped defaults only'
    end

    def source_of_mode
      project_key?(Config::NEW_SPEEDUPS_KEY) ? 'project' : 'default'
    end

    def speedup_rows
      config.file[Config::SPEEDUPS_KEY].keys.sort.map do |name|
        "  #{name.ljust(KEY_WIDTH)} #{state_of(name).ljust(STATE_WIDTH)}#{speedup_source(name)}"
      end
    end

    def state_of(name)
      return HELD_BACK if config.held_back_speedups.include?(name.to_sym)

      config.ignored_speedups.include?(name.to_sym) ? 'disabled' : 'enabled'
    end

    # The mode decides the state of a pending speedup, so its source is the mode's
    def speedup_source(name)
      return 'project' if project_speedups.key?(name)

      config.pending_speedups.include?(name.to_sym) ? source_of_mode : 'default'
    end

    def exclude_rows
      config.file[Config::EXCLUDE_PATHS_KEY].map do |path|
        "  #{sanitize(path).ljust(KEY_WIDTH)} #{exclude_source(path)}"
      end
    end

    def exclude_source(path)
      default_excludes.include?(path) ? 'default' : 'project'
    end

    def project_key?(key)
      config.project_config.key?(key)
    end

    def project_speedups
      config.project_config.fetch(Config::SPEEDUPS_KEY, {})
    end

    def default_excludes
      config.default_config[Config::EXCLUDE_PATHS_KEY]
    end
  end
end
