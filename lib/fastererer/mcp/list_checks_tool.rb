# frozen_string_literal: true

require_relative 'tool'
require_relative '../config'
require_relative '../explanation'
require_relative '../rule_catalog'

module Fastererer
  module MCP
    class ListChecksTool < Tool
      NAME = 'fastererer_list_checks'
      DESCRIPTION =
        'List every performance check fastererer knows, keyed by the name used under speedups in ' \
        '.fastererer.yml, with its rule name, whether this project enables it, a description and ' \
        'a benchmark url. held_back marks a new speedup that stays off until a later release or ' \
        'until the project enables it.'
      INPUT_SCHEMA = { properties: {}, additionalProperties: false }.freeze

      private

      def result
        config = Config.new

        RuleCatalog.all.keys.to_h { |key| [key, describe(Explanation.for(key), config)] }
      end

      def describe(explanation, config)
        {
          'rule' => explanation.rule_name,
          'enabled' => !config.ignored_speedups.include?(explanation.offense_name),
          'held_back' => config.held_back_speedups.include?(explanation.offense_name),
          'description' => explanation.description,
          'url' => explanation.url
        }
      end
    end
  end
end
