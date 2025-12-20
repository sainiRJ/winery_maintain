#!/usr/bin/env ruby

# Simple test script for GrowingSeasonService
# This bypasses Rails test framework and database issues

require "date"
require_relative "app/services/growing_season_service"

puts "🧪 Testing GrowingSeasonService (Standalone)"
puts "=" * 60

# Test current phase determination
puts "\n📋 Testing Phase Determination:"
test_dates = [
  Date.new(2024, 12, 15),  # Dormancy
  Date.new(2024, 1, 15),   # Dormancy
  Date.new(2024, 2, 15),   # Dormancy
  Date.new(2024, 3, 15),   # Bud Break
  Date.new(2024, 4, 15),   # Bud Break
  Date.new(2024, 5, 15),   # Flowering
  Date.new(2024, 6, 15),   # Flowering/Fruit Set
  Date.new(2024, 7, 15),   # Fruit Set/Veraison
  Date.new(2024, 8, 15),   # Veraison/Ripening
  Date.new(2024, 9, 15),   # Ripening/Harvest
  Date.new(2024, 10, 15),  # Ripening/Harvest
  Date.new(2024, 11, 15)  # Harvest
]

test_dates.each do |date|
  phase = GrowingSeasonService.current_phase(date)
  phase_name = GrowingSeasonService.phase_name(phase)
  puts "   #{date.strftime('%B %d, %Y')}: #{phase_name} (#{phase})"
end

# Test current date
puts "\n📋 Current Date Test:"
current_phase = GrowingSeasonService.current_phase
current_phase_name = GrowingSeasonService.phase_name(current_phase)
puts "   Current date (#{Date.today}): #{current_phase_name} (#{current_phase})"

# Test seasonal context
puts "\n📋 Seasonal Context Test:"
[ :dormancy, :bud_break, :flowering, :fruit_set, :veraison, :ripening, :harvest ].each do |phase|
  context = GrowingSeasonService.seasonal_context(phase)
  puts "   #{GrowingSeasonService.phase_name(phase)}: #{context[0..80]}..."
end

# Test focus areas
puts "\n📋 Focus Areas Test:"
[ :dormancy, :ripening, :harvest ].each do |phase|
  focus_areas = GrowingSeasonService.seasonal_focus_areas(phase)
  puts "   #{GrowingSeasonService.phase_name(phase)}: #{focus_areas.join(', ')}"
end

# Test wrap-around logic
puts "\n📋 Wrap-around Logic Test:"
wrap_dates = [
  Date.new(2024, 12, 31),
  Date.new(2025, 1, 1),
  Date.new(2025, 2, 28)
]

wrap_dates.each do |date|
  phase = GrowingSeasonService.current_phase(date)
  puts "   #{date.strftime('%B %d, %Y')}: #{GrowingSeasonService.phase_name(phase)}"
end

puts "\n✅ GrowingSeasonService test completed!"
