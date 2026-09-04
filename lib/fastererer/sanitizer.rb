# frozen_string_literal: true

require_relative 'utf8'

module Fastererer
  # Escapes text that a terminal or a CI log would act on instead of printing
  module Sanitizer
    # Tabs are harmless to a terminal, so they stay out of the escaping
    UNSAFE_CHARS = /[\p{Cc}\p{Bidi_Control}\p{Zl}\p{Zp}&&[^\t]]/
    private_constant :UNSAFE_CHARS

    # CI runners give these openers a meaning in a log
    HASH_MARKER = /#(?=#(?:vso|teamcity)?\[)/
    # Runners also skip leading Unicode whitespace and a byte order mark, which \s does not match
    LOG_MARKER = /#{HASH_MARKER}|\A[[:space:]\uFEFF]*\K:(?=:)/
    private_constant :HASH_MARKER, :LOG_MARKER

    private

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
