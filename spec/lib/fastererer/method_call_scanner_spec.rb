# frozen_string_literal: true

require 'spec_helper'

describe Fastererer::MethodCallScanner do
  include ParserHelpers

  subject(:scanner) { described_class.new(call_element) }

  def second_statement(code)
    Fastererer::Parser.parse(code).statements.body[1]
  end

  context 'when the receiver is a method call named like a chained method' do
    let(:call_element) { parse_first_statement('arr.shuffle.first') }

    it 'flags shuffle.first as an offense' do
      expect(scanner.offenses.map(&:name)).to contain_exactly(:shuffle_first_vs_sample)
    end
  end

  context 'when the call breaks its own rule and the symbol-to-proc rule' do
    let(:call_element) { parse_first_statement('arr.reverse.each { |item| item.save }') }

    it 'collects both offenses' do
      rule_names = scanner.offenses.map(&:name)
      expect(rule_names).to contain_exactly(:reverse_each_vs_reverse_each, :block_vs_symbol_to_proc)
    end
  end

  # call_name, not a duck-typed name match, is what keeps these from reading as chained calls
  context 'when the receiver is a variable named like a chained method' do
    [
      ['shuffle = []', 'shuffle.first'],
      ['reverse = []', 'reverse.each { |element| element }'],
      ['keys = []', 'keys.each { |element| element }'],
      ['map = []', 'map.flatten(1)'],
      ['select = []', 'select.last']
    ].each do |assignment, call|
      context "with #{call}" do
        let(:call_element) { second_statement("#{assignment}\n#{call}") }

        it 'does not flag a false offense' do
          expect(scanner.offenses).to be_empty
        end
      end
    end
  end

  context 'when the call has an implicit receiver' do
    ['first', 'each { |element| element }', 'flatten(1)', 'last', 'include?(2)'].each do |call|
      context "with #{call}" do
        let(:call_element) { parse_first_statement(call) }

        it 'does not flag a false offense' do
          expect(scanner.offenses).to be_empty
        end
      end
    end
  end
end
