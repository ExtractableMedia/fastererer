# frozen_string_literal: true

require 'optparse'
require_relative 'config_report'
require_relative 'file_traverser'
require_relative 'formatters'
require_relative 'init_command'
require_relative 'mcp_command'
require_relative 'painter'
require_relative 'usage_error'
require_relative 'version'

module Fastererer
  class CLI
    OFFENSES_FOUND_STATUS = 1
    USAGE_ERROR_STATUS = 2
    FORMAT_HELP = "Output format: #{Formatters::FORMATS.keys.join(', ')} " \
                  '(text is the default)'.freeze
    private_constant :FORMAT_HELP

    def self.execute(argv: ARGV, out: $stdout, err: $stderr)
      argv = matchable_arguments(argv)
      return InitCommand.new(argv.drop(1), out:, err:).run if argv.first == InitCommand::NAME

      reject_misplaced_init(argv)
      run(parse_options(argv, out:), out:, err:)
    rescue UnknownFormatError, ConfigError, InstallError, UsageError, OptionParser::ParseError => e
      exit_with_usage_error(e, Formatters::Base.new(out:, err:))
    end

    def self.run(options, out:, err:)
      return show_config(options, out) if options[:show_config]
      return McpCommand.run(options) if options[:mcp]

      formatter = Formatters.fetch(options[:format] || 'text').new(out:, err:)
      scan(options, formatter)
    end

    def self.exit_with_usage_error(error, formatter)
      option_error = error.is_a?(OptionParser::ParseError)
      option_error ? formatter.output_option_error(error) : formatter.output_error(error)
      exit USAGE_ERROR_STATUS
    end

    # A path really named init stays reachable as ./init, so the subcommand can win here
    def self.reject_misplaced_init(argv)
      return unless argv.include?(InitCommand::NAME)

      raise UsageError,
            "'#{InitCommand::NAME}' must be the first argument. " \
            "To scan a path named #{InitCommand::NAME}, write ./#{InitCommand::NAME}"
    end

    def self.show_config(options, out)
      if options[:path] || options[:format]
        raise UsageError, '--show-config takes no path or --format. ' \
                          'It reports on the directory you run it from.'
      end

      ConfigReport.new(config: Config.new, out:).render
    end

    # The config is read before the scan, so a broken one reports instead of half-scanning
    def self.scan(options, formatter)
      Painter.disable! if options[:no_color]
      file_traverser = FileTraverser.new(options[:path], formatter:)
      report_held_back_speedups(file_traverser.config, formatter)
      file_traverser.traverse
      formatter.output_all_excluded(options[:path] || '.') if file_traverser.all_excluded?
      exit_with_status_for(file_traverser)
    rescue ConfigError => e
      exit_with_usage_error(e, formatter)
    end

    def self.report_held_back_speedups(config, formatter)
      held_back = config.held_back_speedups
      formatter.output_held_back_speedups(held_back) unless held_back.empty?
    end

    def self.exit_with_status_for(file_traverser)
      exit USAGE_ERROR_STATUS if file_traverser.path_missing?
      exit OFFENSES_FOUND_STATUS if file_traverser.offenses_found?
    end

    # OptionParser matches patterns against every argument, which raises on invalid bytes
    def self.matchable_arguments(argv)
      argv.map { |argument| argument.valid_encoding? ? argument : argument.b }
    end

    def self.parse_options(argv, out:)
      options = {}
      options[:path] = build_parser(options, out).parse(argv).first
      options
    end

    def self.build_parser(options, out)
      OptionParser.new do |opts|
        describe_usage(opts)
        add_output_options(opts, options)
        add_information_options(opts, options, out)
      end
    end

    def self.add_output_options(opts, options)
      opts.on('-f', '--format FORMAT', FORMAT_HELP) do |format|
        options[:format] = format
      end
      opts.on('--no-color', 'Disable ANSI color in output') { options[:no_color] = true }
    end

    def self.add_information_options(opts, options, out)
      opts.on('--show-config', 'Print the effective configuration') do
        options[:show_config] = true
      end
      opts.on('--mcp', 'Start an MCP server on stdio (experimental)') { options[:mcp] = true }
      opts.on('-h', '--help', 'Show this help') { show_help_and_exit(opts, out) }
      opts.on('-v', '--version', 'Show version') { show_version_and_exit(out) }
    end

    def self.describe_usage(opts)
      opts.banner = 'Usage: fastererer [options] [path]'
      opts.separator("\nCommands:")
      command = InitCommand::NAME.ljust(opts.summary_width)
      opts.separator("#{opts.summary_indent}#{command} Write a starter .fastererer.yml")
      opts.separator("\nOptions:")
    end

    def self.show_help_and_exit(opts, out)
      out.puts opts
      exit
    end

    def self.show_version_and_exit(out)
      out.puts VERSION
      exit
    end
  end
end
