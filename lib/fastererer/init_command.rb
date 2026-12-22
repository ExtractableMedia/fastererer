# frozen_string_literal: true

require 'optparse'
require_relative 'installer'
require_relative 'usage_error'
require_relative 'utf8'
require_relative 'version'

module Fastererer
  class InitCommand
    NAME = 'init'

    def initialize(argv, out: $stdout, err: $stderr)
      @argv = argv
      @out = out
      @err = err
      @force = false
    end

    def run
      extra_arguments = parser.parse(argv)
      reject(extra_arguments) if extra_arguments.any?

      Installer.new(out:, err:, force:).call
    end

    private

    attr_reader :argv, :out, :err, :force

    def parser
      OptionParser.new do |opts|
        opts.banner = "Usage: fastererer #{NAME} [--force]"
        opts.on('--force', 'Overwrite an existing configuration file') { @force = true }
        opts.on('-h', '--help', 'Show this help') { show_help_and_exit(opts) }
        opts.on('-v', '--version', 'Show version') { show_version_and_exit }
      end
    end

    def show_help_and_exit(opts)
      out.puts opts
      exit
    end

    def show_version_and_exit
      out.puts VERSION
      exit
    end

    def reject(arguments)
      names = arguments.map { |argument| Utf8.convert(argument) }
      raise UsageError, "'#{NAME}' takes no path, but was given #{names.join(' ')}"
    end
  end
end
