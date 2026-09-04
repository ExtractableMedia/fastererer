# frozen_string_literal: true

require 'pathname'
require_relative 'config_loader'
require_relative 'default_config'
require_relative 'utf8'

module Fastererer
  class Config
    FILE_NAME         = '.fastererer.yml'
    SPEEDUPS_KEY      = ConfigLoader::SPEEDUPS_KEY
    EXCLUDE_PATHS_KEY = ConfigLoader::EXCLUDE_PATHS_KEY
    NEW_SPEEDUPS_KEY  = ConfigLoader::NEW_SPEEDUPS_KEY
    PENDING           = ConfigLoader::PENDING

    def ignored_speedups
      @ignored_speedups ||= speedups_where { |value| !enabled?(value) }
    end

    def pending_speedups
      @pending_speedups ||= speedups_where { |value| value == PENDING }
    end

    def held_back_speedups
      new_speedups_mode == :warn ? pending_speedups : []
    end

    def new_speedups_mode
      @new_speedups_mode ||= ConfigLoader::MODES.fetch(file[NEW_SPEEDUPS_KEY])
    end

    def ignored_files
      @ignored_files ||= file[EXCLUDE_PATHS_KEY].flat_map { |path| Dir[path] }
    end

    def file
      @file ||= default_config.merge(project_config) do |key, default_value, project_value|
        merge_value(key, default_value, project_value)
      end
    end

    def file_location
      @file_location ||= candidate_locations(Dir.pwd).find { |file| File.exist?(file) }
    end

    def default_config
      @default_config ||= DefaultConfig.load
    end

    def project_config
      return {} if file_location.nil?

      @project_config ||= ConfigLoader.load(file_location)
    end

    private

    def speedups_where
      file[SPEEDUPS_KEY].filter_map { |name, value| name.to_sym if yield(value) }
    end

    def enabled?(value)
      value == PENDING ? new_speedups_mode == :enable : value
    end

    # Split as bytes because ascend can raise, but macOS needs the encoding back to open the path
    def candidate_locations(directory)
      Pathname(directory.b).enum_for(:ascend).map do |ancestor|
        Utf8.label(File.join(ancestor.to_s, FILE_NAME).force_encoding(directory.encoding))
      end
    end

    def merge_value(key, default_value, project_value)
      case key
      when SPEEDUPS_KEY      then default_value.merge(project_value)
      when EXCLUDE_PATHS_KEY then default_value | project_value
      else project_value
      end
    end
  end
end
