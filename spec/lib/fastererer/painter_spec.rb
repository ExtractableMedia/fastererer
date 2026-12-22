# frozen_string_literal: true

require 'spec_helper'

describe Fastererer::Painter do
  include EnvHelper

  before { described_class.enable! }
  after { described_class.enable! }

  describe '.paint' do
    let(:stream) { instance_double(IO, tty?: true) }
    let(:red_wrapped) { "\e[31mhello\e[0m" }

    context 'when the stream is a TTY and color is enabled' do
      around { |example| with_env('NO_COLOR', nil) { example.run } }

      it 'wraps the string in ANSI codes' do
        expect(described_class.paint('hello', :red, stream:)).to eq(red_wrapped)
      end
    end

    context 'when NO_COLOR is set to a non-empty value' do
      around { |example| with_env('NO_COLOR', '1') { example.run } }

      it 'returns the bare string' do
        expect(described_class.paint('hello', :red, stream:)).to eq('hello')
      end
    end

    context 'when NO_COLOR is set to an empty value' do
      around { |example| with_env('NO_COLOR', '') { example.run } }

      it 'still wraps the string in ANSI codes' do
        expect(described_class.paint('hello', :red, stream:)).to eq(red_wrapped)
      end
    end

    context 'when Painter has been disabled' do
      before { described_class.disable! }

      around { |example| with_env('NO_COLOR', nil) { example.run } }

      it 'returns the bare string' do
        expect(described_class.paint('hello', :red, stream:)).to eq('hello')
      end
    end

    context 'when Painter has been disabled then re-enabled' do
      before do
        described_class.disable!
        described_class.enable!
      end

      around { |example| with_env('NO_COLOR', nil) { example.run } }

      it 'wraps the string in ANSI codes' do
        expect(described_class.paint('hello', :red, stream:)).to eq(red_wrapped)
      end
    end

    context 'when Painter is disabled and NO_COLOR is empty' do
      before { described_class.disable! }

      around { |example| with_env('NO_COLOR', '') { example.run } }

      it 'returns the bare string' do
        expect(described_class.paint('hello', :red, stream:)).to eq('hello')
      end
    end

    context 'when the stream is not a TTY' do
      let(:stream) { instance_double(IO, tty?: false) }

      around { |example| with_env('NO_COLOR', nil) { example.run } }

      it 'returns the bare string' do
        expect(described_class.paint('hello', :red, stream:)).to eq('hello')
      end
    end

    context 'with an unsupported color' do
      it 'raises ArgumentError' do
        expect { described_class.paint('hello', :purple, stream:) }.to raise_error(ArgumentError)
      end
    end

    describe 'color code mapping' do
      let(:ansi_codes) { { red: "\e[31mx\e[0m", green: "\e[32mx\e[0m", magenta: "\e[35mx\e[0m" } }

      around { |example| with_env('NO_COLOR', nil) { example.run } }

      it 'wraps each color in the correct ANSI code', :aggregate_failures do
        ansi_codes.each do |color, wrapped_text|
          expect(described_class.paint('x', color, stream:)).to eq(wrapped_text)
        end
      end
    end
  end
end
