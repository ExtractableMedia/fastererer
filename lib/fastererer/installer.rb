# frozen_string_literal: true

require_relative 'config'
require_relative 'sanitizer'
require_relative 'utf8'

module Fastererer
  class InstallError < StandardError; end

  # Only new_speedups is live in the stub, so an unedited file changes nothing else
  class Installer
    include Sanitizer

    STUB = <<~YAML
      # .fastererer.yml — fastererer configuration
      #
      # Everything here is optional. Anything you leave out keeps the value fastererer ships with,
      # so this file holds only your overrides. Run `fastererer --show-config` to see what is in
      # effect and where each value came from.
      #
      # Reference: https://github.com/ExtractableMedia/fastererer#configuration

      # How speedups added in a future release behave when you upgrade:
      #   enable  - active as soon as you upgrade (what `fastererer init` assumes you want)
      #   warn    - named on stderr, but report no offenses (the default when this is not set)
      #   disable - stay off, silently
      new_speedups: enable

      # Turn individual speedups off. Only the keys you list change; every other speedup stays on.
      # `fastererer --show-config` lists them all.
      #
      # speedups:
      #   each_with_index_vs_while: false
      #   gsub_vs_tr: false

      # Extra paths to skip. These are ADDED to the shipped defaults (tmp/**/*.rb, vendor/**/*.rb,
      # node_modules/**/*.rb) — listing your own does not replace them.
      #
      # exclude_paths:
      #   - 'db/schema.rb'
    YAML

    def initialize(out: $stdout, err: $stderr, force: false)
      @path = Utf8.label(File.join(Dir.pwd, Config::FILE_NAME))
      @out = out
      @err = err
      @force = force
    end

    def call
      previous_location = Config.new.file_location
      write_stub
      out.puts("Created #{sanitize(path)}")
      output_hidden_config(previous_location) unless [nil, path].include?(previous_location)
    end

    private

    attr_reader :path, :out, :err, :force

    def write_stub
      # Writing through a link would overwrite the file it points to
      File.delete(path) if force && File.symlink?(path)
      File.write(path, STUB, mode: force ? 'w' : 'wx', encoding: Encoding::UTF_8)
    rescue SystemCallError => e
      raise InstallError, problem_in(e)
    end

    def problem_in(error)
      name = Utf8.convert(path)
      return "#{name} already exists. Pass --force to overwrite it." if error.is_a?(Errno::EEXIST)

      "Cannot write #{name}: #{SystemCallError.new(error.errno).message}"
    end

    def output_hidden_config(location)
      err.puts <<~NOTICE
        fastererer: runs from this directory no longer use '#{sanitize(location)}'.
        Its settings are not inherited, so copy over any you want to keep.
      NOTICE
    end
  end
end
