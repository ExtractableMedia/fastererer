route_sets.each do |routes|

end

route_sets.each do |routes|
  routes.finalize!
end

route_sets.each do |route|
  route.finalize!
  puts route.name
end

route_sets.each do |routes|
  [].finalize!
end

route_sets.each(&:finalize!)

route_sets.each(:oppa) do |route|
  route.finalize!
end

route_sets.each do |routes|
  routes.finalize!(1)
end

route_sets.each do |routes|
  routes.finalize do
    puts 'opp'
  end
end

route_sets.each { |routes| routes.finalize! }

numbers = [1, 2, 3, 4, 5]
numbers.each { |number| number.to_s }
numbers.map { |number| number.to_s }
numbers.any? { |number| number.even? }
numbers.find { |number| number.even? }

instance_eval { |_| method_call_without_receiver }
instance_eval { |object| object.to_s }

proc { |rule| rule.should_use_symbol }
lambda { |rule| rule.should_use_symbol }
->(obj) { obj.cannot_use_symbol }

numbers.map { |number = 0| number.to_s }
numbers.map { |*numbers| numbers.to_s }
numbers.map { |number| number&.to_s }

route_sets.each { |(name, routes), index| finalize }
route_sets.each { |name, (routes, index)| name.to_s }

numbers.each_with_index { |number| number.to_s }
numbers.map.with_index { |number| number.to_s }
numbers.sort { |number| number.to_s }
numbers.sort! { |number| number.to_s }
numbers.min { |number| number.to_s }
numbers.max { |number| number.to_s }
numbers.minmax { |number| number.to_s }
numbers.inject { |number| number.to_s }
numbers.reduce { |number| number.to_s }
numbers.chunk_while { |number| number.to_s }
numbers.slice_when { |number| number.to_s }
Hash.new { |hash| hash.size }

route_sets.each { |route,| route.to_s }
route_sets.each { |route, *| route.to_s }
route_sets.each { |route, index: 0| route.to_s }
route_sets.each { |route, **options| route.to_s }

route_sets.each { |route = 1, index| route.to_s }
