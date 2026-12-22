# frozen_string_literal: true

require 'spec_helper'
require 'json'

describe Fastererer::Formatters::JsonFormatter do
  include FormatterHelpers

  subject(:formatter) { described_class.new(out: out, err: err) }

  let(:out) { StringIO.new }
  let(:err) { StringIO.new }
  let(:document) { JSON.parse(out.string) }

  describe '#render' do
    context 'with offenses given out of order' do
      let(:findings) do
        [finding(path: 'b.rb', line: 9, rule_name: 'Performance/Bbb', description: 'Slow B',
                 rule_key: 'bbb'),
         finding(path: 'a.rb', line: 2, rule_name: 'Performance/Aaa', description: 'Slow A',
                 rule_key: 'aaa')]
      end

      let(:expected_offenses) do
        [
          { 'path' => 'a.rb', 'line' => 2, 'rule' => 'Performance/Aaa', 'rule_key' => 'aaa',
            'message' => 'Slow A', 'url' => 'https://e.test' },
          { 'path' => 'b.rb', 'line' => 9, 'rule' => 'Performance/Bbb', 'rule_key' => 'bbb',
            'message' => 'Slow B', 'url' => 'https://e.test' }
        ]
      end

      before { formatter.render(report(findings: findings, inspected: 2)) }

      it 'reports the tool version under metadata' do
        expect(document['metadata']).to eq('fastererer_version' => Fastererer::VERSION)
      end

      it 'reports run counts under summary' do
        expect(document['summary']).to eq(
          'offense_count' => 2, 'inspected_file_count' => 2, 'unparsable_file_count' => 0
        )
      end

      it 'lists offenses sorted by path then line' do
        expect(document['offenses']).to eq(expected_offenses)
      end

      it 'ends stdout with a single trailing newline' do
        expect(out.string).to end_with("}\n")
      end
    end

    context 'with two offenses on one line' do
      let(:findings) do
        %w[bbb aaa].map { |key| finding(path: 'a.rb', line: 2, description: 'Slow', rule_key: key) }
      end

      before { formatter.render(report(findings: findings, inspected: 1)) }

      it 'lists them in rule key order' do
        rule_keys = document['offenses'].map { |offense| offense['rule_key'] }
        expect(rule_keys).to eq(%w[aaa bbb])
      end
    end

    context 'with a bidirectional control in an offense path' do
      let(:findings) { [finding(path: "a\u202Eb.rb", line: 2, description: 'Slow')] }

      before { formatter.render(report(findings: findings, inspected: 1)) }

      it 'escapes it without changing the parsed path', :aggregate_failures do
        expect(out.string).to be_ascii_only
        expect(document['offenses'].first['path']).to eq("a\u202Eb.rb")
      end
    end

    context 'with CI log markers in an offense path' do
      let(:path) { '##[a]\\##vso[b]##teamcity[c].rb' }

      before { formatter.render(report(findings: [finding(path:, line: 2, description: 'Slow')])) }

      it 'escapes them without changing the parsed path', :aggregate_failures do
        expect(out.string).to include('\u0023#[a]', '\u0023#vso[b]\u0023#teamcity[c].rb')
        expect(document['offenses'].first['path']).to eq(path)
      end
    end

    context 'with no offenses' do
      before { formatter.render(report(inspected: 3)) }

      it 'emits a valid document with an empty offenses array' do
        expect(document['offenses']).to eq([])
      end
    end

    context 'with a missing path' do
      before { formatter.render(report(inspected: 1, missing: 'nope.rb')) }

      it 'routes the missing-path message to stderr' do
        expect(err.string).to eq("No such file or directory - nope.rb\n")
      end

      it 'keeps stdout pure JSON' do
        expect(document['summary']['inspected_file_count']).to eq(1)
      end
    end

    context 'with a control character in a diagnostic path' do
      let(:unparsable) { "ev\e[31mIL.rb - Err - boom" }

      before do
        formatter.render(report(inspected: 1, missing: "no\e[31mpe", unparsable: [unparsable]))
      end

      it 'escapes control bytes instead of letting them reach the terminal', :aggregate_failures do
        expect(err.string).to include('no\\x1B[31mpe')
        expect(err.string).not_to include("\e")
      end
    end

    context 'with the first and last character of each escaped range in a diagnostic path' do
      let(:edges) { "\u{0 8 A 1F 7F 9F 61C 200E 200F 2028 202E 2066 2069}" }
      let(:escaped_edges) do
        '\\x00\\x08\\x0A\\x1F\\x7F\\u009F\\u061C\\u200E\\u200F\\u2028\\u202E\\u2066\\u2069'
      end

      before { formatter.render(report(missing: edges)) }

      it 'escapes every one' do
        expect(err.string).to eq("No such file or directory - #{escaped_edges}\n")
      end
    end

    context 'with the neighbors of each escaped range in a diagnostic path' do
      let(:neighbors) { "\t ~\u00A0\u061B\u200D\u2010\u2027\u202F\u2065\u206A" }

      before { formatter.render(report(missing: neighbors)) }

      it 'leaves them as they are' do
        expect(err.string).to eq("No such file or directory - #{neighbors}\n")
      end
    end

    context 'with a C1 control character in a diagnostic path' do
      before { formatter.render(report(missing: "no\u009B31mpe\u0085")) }

      it 'escapes it by code point' do
        expect(err.string).to eq("No such file or directory - no\\u009B31mpe\\u0085\n")
      end
    end

    context 'with bidirectional controls in a diagnostic path' do
      before { formatter.render(report(missing: "a\u202Ebr.exe\u2066z")) }

      it 'escapes them so the path cannot display as another name' do
        expect(err.string).to eq("No such file or directory - a\\u202Ebr.exe\\u2066z\n")
      end
    end

    context 'with CI log markers in a diagnostic' do
      let(:unparsable) do
        ['::a::.rb', "\t\u00A0\u3000::a.rb", "\uFEFF::a.rb", 'a##[b].rb', '###[a].rb',
         '##vso[a].rb', '##teamcity[a].rb']
      end
      let(:escaped) do
        ['\x3A:a::.rb', "\t\u00A0\u3000\\x3A:a.rb", "\uFEFF\\x3A:a.rb", 'a\x23#[b].rb',
         '#\x23#[a].rb', '\x23#vso[a].rb', '\x23#teamcity[a].rb']
      end

      before { formatter.render(report(unparsable:)) }

      it 'escapes the first character of each' do
        expect(err.string.lines(chomp: true)).to eq(escaped)
      end
    end

    context 'with a line break before a double colon in a diagnostic' do
      before { formatter.render(report(unparsable: [" \n::a.rb"])) }

      it 'escapes the line break, which leaves the colons mid-line' do
        expect(err.string).to eq(" \\x0A::a.rb\n")
      end
    end

    context 'with a diagnostic that only resembles a CI log marker' do
      let(:unparsable) { ['Foo::Bar.rb', ':a.rb', '#[a].rb', '##a.rb', '#vso[a].rb', '##a[b].rb'] }

      before { formatter.render(report(unparsable:)) }

      it 'leaves it as it is' do
        expect(err.string.lines(chomp: true)).to eq(unparsable)
      end
    end

    context 'with a diagnostic path in another encoding' do
      before { formatter.render(report(missing: 'café.rb'.encode(Encoding::ISO_8859_1))) }

      it 'transcodes it to UTF-8' do
        expect(err.string).to eq("No such file or directory - café.rb\n")
      end
    end

    context 'with unparsable files' do
      before { formatter.render(report(inspected: 1, unparsable: ['bad.rb - Err - boom'])) }

      it 'counts them under summary' do
        expect(document['summary']['unparsable_file_count']).to eq(1)
      end

      it 'routes their paths to stderr, keeping stdout pure JSON' do
        expect(err.string).to include('bad.rb - Err - boom')
      end
    end
  end
end
