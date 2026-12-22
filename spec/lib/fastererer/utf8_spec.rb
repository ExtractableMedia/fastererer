# frozen_string_literal: true

require 'spec_helper'
require 'fastererer/utf8'

describe Fastererer::Utf8 do
  describe '.label' do
    it 'labels binary text as UTF-8 without changing its bytes' do
      expect(described_class.label("caf\xFF.rb".b)).to eq("caf\xFF.rb")
    end

    it 'leaves text in another encoding as it is' do
      latin_text = 'café.rb'.encode(Encoding::ISO_8859_1)
      expect(described_class.label(latin_text)).to eq(latin_text)
    end
  end

  describe '.convert' do
    let(:converted_text) { described_class.convert(text) }

    context 'with text in an encoding Ruby can convert' do
      let(:text) { 'café.rb'.encode(Encoding::ISO_8859_1) }

      it 'transcodes it' do
        expect(converted_text).to eq('café.rb')
      end
    end

    context 'with UTF-8 text holding an invalid byte' do
      let(:text) { "a\xFF.rb" }

      it 'replaces the byte' do
        expect(converted_text).to eq("a\uFFFD.rb")
      end
    end

    context 'with a byte that is invalid in its own encoding' do
      let(:text) { "a\x81".dup.force_encoding(Encoding::Shift_JIS) }

      it 'replaces the byte instead of raising' do
        expect(converted_text).to eq("a\uFFFD")
      end
    end

    context 'with a byte its encoding leaves undefined' do
      let(:text) { "a\x81.rb".dup.force_encoding(Encoding::Windows_1252) }

      it 'replaces the byte instead of raising' do
        expect(converted_text).to eq("a\uFFFD.rb")
      end
    end

    [Encoding::BINARY, Encoding::US_ASCII].each do |encoding|
      context "with UTF-8 bytes tagged as #{encoding}" do
        let(:text) { 'café.rb'.dup.force_encoding(encoding).freeze }

        it 'keeps them readable' do
          expect(converted_text).to eq('café.rb')
        end
      end
    end

    context 'with binary text that is not valid UTF-8' do
      let(:text) { "a\xFF.rb".b }

      it 'replaces the invalid byte' do
        expect(converted_text).to eq("a\uFFFD.rb")
      end
    end

    context 'with an encoding that has no UTF-8 converter' do
      let(:text) { "a\xA4\xA4".dup.force_encoding(Encoding::EUC_TW) }

      it 'replaces the bytes instead of raising' do
        expect(converted_text).to eq("a\uFFFD\uFFFD")
      end
    end

    context 'with a malformed byte that its converter lets through' do
      let(:text) { "<a\xD4\xC2\x9B>".dup.force_encoding(Encoding::CESU_8) }

      it 'replaces the byte' do
        expect(converted_text).to eq("<a\uFFFD\uFFFD>")
      end
    end

    context 'with an object that is not a string' do
      let(:text) { ArgumentError }

      it 'converts its string form' do
        expect(converted_text).to eq('ArgumentError')
      end
    end
  end
end
