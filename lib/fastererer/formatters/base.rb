# frozen_string_literal: true

require_relative '../utf8'

module Fastererer
  module Formatters
    class Base
      # Tabs are harmless to a terminal, so they stay out of the escaping
      UNSAFE_CHARS = /[\p{Cc}\p{Bidi_Control}\p{Zl}\p{Zp}&&[^\t]]/
      private_constant :UNSAFE_CHARS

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

      private

      attr_reader :out, :err

      # Undecorated on purpose for the machine formats; TextFormatter overrides with color
      def output_diagnostics(report)
        missing_path = report.missing_path

        err.puts("No such file or directory - #{sanitize(missing_path)}") if missing_path
        report.unparsable_files.each { |unparsable_file| err.puts(sanitize(unparsable_file.to_s)) }
      end

      def sanitize(text)
        Utf8.convert(text).gsub(UNSAFE_CHARS) { |char| escape(char.ord) }
      end

      def escape(codepoint)
        format(codepoint > 0x7F ? '\\u%04X' : '\\x%02X', codepoint)
      end
    end
  end
end
