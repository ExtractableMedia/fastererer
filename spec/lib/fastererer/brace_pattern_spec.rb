# frozen_string_literal: true

require 'spec_helper'

describe Fastererer::BracePattern do
  describe '.combinations' do
    {
      'no braces' => ['lib/**/*.rb', 1],
      'one group' => ['{app,lib,spec}/*.rb', 3],
      'several groups' => ['{app,lib}/{a,b,c}.rb', 6],
      'an empty alternative' => ['lib/a{,_b}.rb', 2],
      'a comma outside any group' => ['a,b.rb', 1],
      'escaped braces' => ['\{a,b\}.rb', 1],
      'an unopened brace' => ['a}{b,c}.rb', 2],
      'an unclosed brace' => ['{a,b', 1]
    }.each do |description, (pattern, count)|
      it "returns #{count} for #{description}" do
        expect(described_class.combinations(pattern)).to eq(count)
      end
    end

    it 'never returns fewer than Dir expands for a nested group' do
      expect(described_class.combinations('{a,{b,c}}')).to be >= 3
    end
  end
end
