# frozen_string_literal: true

require 'fastererer/offense'

module Fastererer
  module Offensive
    def offenses
      @offenses ||= []
    end

    private

    def add_offense(offense_name)
      offenses.push(Fastererer::Offense.new(offense_name, element.location.start_line))
    end
  end
end
