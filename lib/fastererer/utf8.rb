# frozen_string_literal: true

module Fastererer
  module Utf8
    # Under an ASCII locale Ruby gives these labels to paths whose bytes are UTF-8
    MISLABELED_ENCODINGS = [Encoding::BINARY, Encoding::US_ASCII].freeze
    private_constant :MISLABELED_ENCODINGS

    class << self
      # Keeps every byte, so a labeled path still opens its file
      def label(text)
        string = text.to_s
        MISLABELED_ENCODINGS.include?(string.encoding) ? relabel(string) : string
      end

      def convert(text)
        string = label(text)
        relabel(string.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)).scrub
      rescue Encoding::ConverterNotFoundError
        relabel(string).scrub
      end

      private

      # Ruby can mark malformed converter output as valid; the binary copy makes scrub look again
      def relabel(string)
        string.b.force_encoding(Encoding::UTF_8)
      end
    end
  end
end
