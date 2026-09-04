# frozen_string_literal: true

require_relative '../sanitizer'

module Fastererer
  module Formatters
    class Base
      include Sanitizer

      def initialize(out: $stdout, err: $stderr)
        @out = out
        @err = err
      end

      def output_error(error)
        err.puts(sanitize(error.message))
      end

      # Only the arguments are escaped, because OptionParser puts its suggestion on a second line
      def output_option_error(error)
        error.args.map! { |argument| sanitize(argument) }
        err.puts(error.message)
      end

      def output_held_back_speedups(names)
        subject = names.one? ? 'speedup is' : 'speedups are'
        err.puts <<~NOTICE
          fastererer: #{names.count} new #{subject} held back: #{names.join(', ')}.
          Set new_speedups to `enable` to turn them on, or decide one at a time under `speedups:`.
        NOTICE
      end

      def output_all_excluded(path)
        err.puts <<~NOTICE
          fastererer: every Ruby file in '#{sanitize(path)}' is excluded, so nothing was scanned.
          Check exclude_paths and the default excludes, or name a file directly to scan it anyway.
        NOTICE
      end

      private

      attr_reader :out, :err

      # Undecorated on purpose for the machine formats; TextFormatter overrides with color
      def output_diagnostics(report)
        missing_path = report.missing_path

        err.puts("No such file or directory - #{sanitize(missing_path)}") if missing_path
        report.unparsable_files.each { |unparsable_file| err.puts(sanitize(unparsable_file.to_s)) }
      end
    end
  end
end
