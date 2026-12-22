# frozen_string_literal: true

require 'spec_helper'

describe Fastererer::ReportDocument do
  include FormatterHelpers

  subject(:document) { described_class.new(report(findings:, inspected: 3, unparsable:)).to_h }

  let(:unparsable) { ['bad.rb - Err - boom'] }
  let(:findings) do
    [['b.rb', 1, 'aaa'], ['a.rb', 9, 'aaa'], ['a.rb', 2, 'bbb'], ['a.rb', 2, 'aaa']]
      .map { |path, line, rule_key| finding(path:, line:, rule_key:, description: 'Slow') }
  end

  describe '#to_h' do
    it 'counts the run under summary' do
      expect(document['summary']).to eq(
        'offense_count' => 4, 'inspected_file_count' => 3, 'unparsable_file_count' => 1
      )
    end

    it 'sorts offenses by path, line and rule key' do
      positions = document['offenses'].map { |row| row.values_at('path', 'line', 'rule_key') }
      sorted = [['a.rb', 2, 'aaa'], ['a.rb', 2, 'bbb'], ['a.rb', 9, 'aaa'], ['b.rb', 1, 'aaa']]
      expect(positions).to eq(sorted)
    end

    it 'describes each offense' do
      expect(document['offenses'].first).to eq(
        'path' => 'a.rb', 'line' => 2, 'rule' => 'Performance/SlowThing', 'rule_key' => 'aaa',
        'message' => 'Slow', 'url' => 'https://e.test'
      )
    end
  end
end
