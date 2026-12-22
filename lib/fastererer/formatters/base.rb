# frozen_string_literal: true

require_relative '../utf8'

module Fastererer
  module Formatters
    class Base
      # Tabs are harmless to a terminal, so they stay out of the escaping
      UNSAFE_CHARS = /[\p{Cc}\p{Bidi_Control}\p{Zl}\p{Zp}&&[^\t]]/
      private_constant :UNSAFE_CHARS

      # CI runners give these openers a meaning in a log
      HASH_MARKER = /#(?=#(?:vso|teamcity)?\[)/
      # Runners also skip leading Unicode whitespace and a byte order mark, which \s does not match
      LOG_MARKER = /#{HASH_MARKER}|\A[[:space:]\uFEFF]*\K:(?=:)/
      private_constant :HASH_MARKER, :LOG_MARKER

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

      # Names are escaped before the join, which can raise on two encodings
      def output_held_back_speedups(names)
        subject = names.one? ? 'speedup is' : 'speedups are'
        list = names.map { |name| sanitize(name) }.join(', ')
        err.puts "fastererer: #{names.count} new #{subject} held back: #{list}.",
                 'Set new_speedups to `enable` to turn new speedups on, or list them under ' \
                 '`speedups:` to decide one at a time.'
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

      def sanitize(text)
        escaped = Utf8.convert(text).gsub(UNSAFE_CHARS) { |char| escape(char.ord) }
        escaped.gsub(LOG_MARKER) { |char| escape(char.ord) }
      end

      # JSON holds a # only inside strings, where the escape parses back to it
      def escape_hash_markers(json)
        json.gsub(HASH_MARKER) { '\u0023' }
      end

      def escape(codepoint)
        format(codepoint > 0x7F ? '\\u%04X' : '\\x%02X', codepoint)
      end
    end
  end
end
