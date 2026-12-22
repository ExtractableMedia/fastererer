# frozen_string_literal: true

module Fastererer
  module BracePattern
    # An upper bound: nested groups are multiplied together, although Dir expands them to fewer
    def self.combinations(pattern)
      open_groups = []
      pattern.gsub(/\\./m, '').scan(/[{,}]/).reduce(1) do |total, character|
        case character
        when '{' then open_groups.push(1)
        when ',' then open_groups[-1] += 1 if open_groups.any?
        else total *= open_groups.pop || 1
        end
        total
      end
    end
  end
end
