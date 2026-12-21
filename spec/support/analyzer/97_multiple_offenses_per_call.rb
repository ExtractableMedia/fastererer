ARRAY.reverse.each { |item| item.save }

HASH.keys.each { |key| key.save }

ARRAY.each_with_index { |item| item.save }

ARRAY.sort { |item| item.save }

ARRAY.shuffle.first { |item| item.save }

ARRAY.reverse.each { |item| puts item }

ARRAY.each { |item| item.save }

ARRAY.select(&:active?).first { |item| item.save }

ARRAY.select(&:active?).last { |item| item.save }

(1..10).include? { |item| item.save }
