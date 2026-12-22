# frozen_string_literal: true

require 'bundler/gem_tasks'
require 'rspec/core/rake_task'
require 'rubocop/rake_task'

desc 'Run all RSpec tests'
# The default pattern would count as a narrowed run in .simplecov and skip the coverage floors
RSpec::Core::RakeTask.new(:spec) { |task| task.pattern = 'spec' }

RuboCop::RakeTask.new

task default: %i[spec rubocop]
