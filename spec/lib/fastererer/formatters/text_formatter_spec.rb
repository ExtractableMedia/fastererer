# frozen_string_literal: true

require 'spec_helper'

describe Fastererer::Formatters::TextFormatter do
  include EnvHelper
  include FormatterHelpers

  subject(:formatter) { described_class.new(out: out, err: err) }

  let(:out) { StringIO.new }
  let(:err) { StringIO.new }

  around { |example| with_env('NO_COLOR', nil) { example.run } }

  describe '#render' do
    context 'with offenses across files and rules' do
      let(:findings) do
        [finding(path: 'a.rb', line: 1, rule_name: 'Performance/Aaa', description: 'Slow A'),
         finding(path: 'a.rb', line: 2, rule_name: 'Performance/Aaa', description: 'Slow A'),
         finding(path: 'a.rb', line: 3, rule_name: 'Performance/Bbb', description: 'Slow B'),
         finding(path: 'b.rb', line: 5, rule_name: 'Performance/Aaa', description: 'Slow A')]
      end

      let(:expected_output) do
        <<~OUTPUT
          a.rb:1: W: Performance/Aaa: Slow A. (https://e.test)
          a.rb:2: W: Performance/Aaa: Slow A. (https://e.test)
          a.rb:3: W: Performance/Bbb: Slow B. (https://e.test)

          b.rb:5: W: Performance/Aaa: Slow A. (https://e.test)

          2 files inspected, 4 offenses detected
        OUTPUT
      end

      before { formatter.render(report(findings: findings, inspected: 2)) }

      it 'groups by file then rule, blank line per file, then statistics on stdout' do
        expect(out.string).to eq(expected_output)
      end

      it 'writes nothing to stderr' do
        expect(err.string).to be_empty
      end
    end

    context 'with a missing path' do
      before { formatter.render(report(inspected: 1, missing: 'nope.rb')) }

      it 'routes the missing-path message to stderr' do
        expect(err.string).to eq("No such file or directory - nope.rb\n")
      end

      it 'keeps stdout to the statistics line only' do
        expect(out.string).to eq("1 file inspected, 0 offenses detected\n")
      end
    end

    context 'with a control character in every scanned path' do
      let(:findings) { [finding(path: "a\e.rb", line: 1, description: 'Slow A')] }
      let(:unparsable) { Fastererer::ErrorData.new("bad\e.rb", 'Err', 'boom') }

      before do
        formatter.render(report(findings:, missing: "no\e.rb", unparsable: [unparsable]))
      end

      it 'escapes it in the offense line on stdout' do
        expect(out.string).to start_with('a\\x1B.rb:1: W: ')
      end

      it 'escapes it in the diagnostics on stderr', :aggregate_failures do
        expect(err.string).to include('no\\x1B.rb')
        expect(err.string).to include('bad\\x1B.rb - Err - boom')
      end
    end

    context 'with an offense path that is a single colon' do
      before { formatter.render(report(findings: [finding(path: ':', line: 1, description: 'A')])) }

      it 'escapes the marker it forms with the line number separator' do
        expect(out.string).to start_with('\x3A:1: W: ')
      end
    end

    context 'with a CI log marker in every scanned path' do
      let(:findings) { [finding(path: '::a.rb', line: 1, description: 'Slow A')] }
      let(:unparsable) { Fastererer::ErrorData.new('::b.rb', 'Err', 'boom ##[c]') }

      before { formatter.render(report(findings:, missing: '##[d].rb', unparsable: [unparsable])) }

      it 'escapes it in the offense line on stdout' do
        expect(out.string).to start_with('\x3A:a.rb:1: W: ')
      end

      it 'escapes it in the diagnostics on stderr', :aggregate_failures do
        expect(err.string).to include('No such file or directory - \x23#[d].rb')
        expect(err.string).to include('\x3A:b.rb - Err - boom \x23#[c]')
      end
    end

    context 'with unparsable files' do
      let(:unparsable) { Fastererer::ErrorData.new('bad.rb', 'Err', 'boom') }

      before { formatter.render(report(inspected: 1, unparsable: [unparsable])) }

      it 'routes the parse-error block to stderr', :aggregate_failures do
        expect(err.string).to include('Unprocessable files were:')
        expect(err.string).to include('bad.rb - Err - boom')
      end

      it 'keeps the offense payload off stderr-bound stdout' do
        expect(out.string).to eq("1 file inspected, 0 offenses detected, 1 unparsable file found\n")
      end
    end

    context 'when only stdout is a terminal' do
      let(:findings) { [finding(path: 'a.rb', line: 1, description: 'Slow A')] }
      let(:unparsable) { [Fastererer::ErrorData.new('bad.rb', 'Err', 'boom')] }

      before do
        allow(out).to receive(:tty?).and_return(true)
        formatter.render(report(findings:, inspected: 1, missing: 'no.rb', unparsable:))
      end

      it 'colors the offense line and every statistic', :aggregate_failures do
        expect(out.string).to start_with("\e[31ma.rb:1\e[0m: \e[35mW\e[0m: ")
        expect(out.string).to include("\e[32m1 file inspected\e[0m, \e[31m1 offense detected\e[0m")
        expect(out.string).to end_with("\e[31m1 unparsable file found\e[0m\n")
      end

      it 'leaves stderr plain' do
        expect(err.string).to start_with("No such file or directory - no.rb\n")
      end
    end

    context 'when stdout is a terminal and there are no offenses' do
      before { allow(out).to receive(:tty?).and_return(true) }

      it 'colors the offense count green' do
        formatter.render(report(inspected: 1))
        expect(out.string).to eq("\e[32m1 file inspected\e[0m, \e[32m0 offenses detected\e[0m\n")
      end
    end

    context 'when only stderr is a terminal' do
      let(:findings) { [finding(path: 'a.rb', line: 1, description: 'Slow A')] }

      before do
        allow(err).to receive(:tty?).and_return(true)
        formatter.render(report(findings:, inspected: 1, missing: 'no.rb'))
      end

      it 'colors the missing-path message' do
        expect(err.string).to eq("\e[31mNo such file or directory - no.rb\e[0m\n")
      end

      it 'leaves stdout plain' do
        expect(out.string).not_to include("\e")
      end
    end
  end

  describe '#output_error' do
    context 'when stderr is a terminal' do
      before { allow(err).to receive(:tty?).and_return(true) }

      it 'prints the escaped message in red on stderr' do
        formatter.output_error(StandardError.new("no\e"))
        expect(err.string).to eq("\e[31mno\\x1B\e[0m\n")
      end
    end

    context 'when only stdout is a terminal' do
      before { allow(out).to receive(:tty?).and_return(true) }

      it 'prints the message on stderr without color' do
        formatter.output_error(StandardError.new('no'))
        expect(err.string).to eq("no\n")
      end
    end
  end
end
