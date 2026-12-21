# frozen_string_literal: true

require 'spec_helper'

describe Fastererer::Analyzer do
  subject(:analyzer) { described_class.new(test_file_path) }

  let(:test_file_path) do
    RSpec.root.join('support', 'analyzer', '97_multiple_offenses_per_call.rb')
  end

  before { analyzer.scan }

  {
    reverse_each_vs_reverse_each: [1, 11],
    keys_each_vs_each_key: [3],
    each_with_index_vs_while: [5],
    sort_vs_sort_by: [7],
    shuffle_first_vs_sample: [9],
    select_first_vs_detect: [15],
    select_last_vs_reverse_detect: [17],
    include_vs_cover_on_range: [19],
    block_vs_symbol_to_proc: [1, 3, 5, 7, 9, 13, 15, 17, 19]
  }.each do |rule_name, offending_lines|
    it "flags #{rule_name} on every line that breaks it" do
      expect(analyzer.errors[rule_name].map(&:line)).to match_array(offending_lines)
    end
  end
end
