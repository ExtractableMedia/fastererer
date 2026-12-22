# frozen_string_literal: true

module Fastererer
  module Formatters
    class Base
      # Tabs are harmless to a terminal, so they stay out of the escaping
      UNSAFE_CHARS = /[\p{Cc}\p{Bidi_Control}&&[^\t]]/
      private_constant :UNSAFE_CHARS

      def initialize(out: $stdout, err: $stderr)
        @out = out
        @err = err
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
        utf8_text = text.to_s.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).scrub
        utf8_text.gsub(UNSAFE_CHARS) { |char| escape(char.ord) }
      end

      def escape(codepoint)
        format(codepoint > 0x7F ? '\\u%04X' : '\\x%02X', codepoint)
      end
    end
  end
end
