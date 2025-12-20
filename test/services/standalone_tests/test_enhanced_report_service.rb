#!/usr/bin/env ruby

# Simple test script for enhanced VineyardBlockReportService
# This bypasses Rails test framework and database issues

require "date"

# Monkey-patch present? for Rails compatibility in plain Ruby
class String
  def present?
    !empty?
  end
end
class NilClass
  def present?
    false
  end
end
class Object
  def present?
    true
  end
end

# Mock VineyardBlock class for testing
class MockVineyardBlock
  attr_reader :id, :name, :variety, :grower, :vine_spacing, :trellis_system,
              :sub_ava, :micro_ava, :soil_type, :average_vigor, :zipcode, :assessment

  def initialize(attributes = {})
    @id = attributes[:id] || 1
    @name = attributes[:name] || "Test Block"
    @variety = attributes[:variety] || "Cabernet Sauvignon"
    @grower = attributes[:grower] || "Test Grower"
    @vine_spacing = attributes[:vine_spacing] || "6'x8'"
    @trellis_system = attributes[:trellis_system] || "VSP"
    @sub_ava = attributes[:sub_ava] || "Napa Valley"
    @micro_ava = attributes[:micro_ava] || "Oakville"
    @soil_type = attributes[:soil_type] || "Clay Loam"
    @average_vigor = attributes[:average_vigor] || "High"
    @zipcode = attributes[:zipcode] || "94558"
    @assessment = attributes[:assessment] || nil
  end

  # Simulate Rails' present? for all attributes
  def present?
    !nil? && !(self.respond_to?(:empty?) && self.empty?)
  end

  def method_missing(method, *args, &block)
    if method.to_s.end_with?("_present?")
      attr = method.to_s.sub(/_present\?$/, "")
      value = self.send(attr) rescue nil
      return value && !(value.respond_to?(:empty?) && value.empty?)
    end
    super
  end

  def respond_to_missing?(method, include_private = false)
    method.to_s.end_with?("_present?") || super
  end
end

# Load our services
require_relative "app/services/growing_season_service"
require_relative "app/services/vineyard_block_report_service"

puts "🧪 Testing Enhanced VineyardBlockReportService (Standalone)"
puts "=" * 70

# Create test vineyard block
vineyard_block = MockVineyardBlock.new(
  name: "North Hill",
  variety: "Cabernet Sauvignon",
  grower: "Smith Vineyards",
  zipcode: "94558"
)

puts "\n📋 Test Vineyard Block:"
puts "   Name: #{vineyard_block.name}"
puts "   Variety: #{vineyard_block.variety}"
puts "   Zipcode: #{vineyard_block.zipcode}"

# Test current growing season phase
puts "\n📋 Current Growing Season Phase:"
current_phase = GrowingSeasonService.current_phase
phase_name = GrowingSeasonService.phase_name(current_phase)
puts "   Phase: #{phase_name} (#{current_phase})"

# Generate enhanced report
puts "\n📋 Enhanced Report Output:"
puts "-" * 50

begin
  report = VineyardBlockReportService.generate(vineyard_block)
  puts report
rescue => e
  puts "Error generating report: #{e.message}"
  puts e.backtrace.first(5)
end

puts "\n✅ Enhanced VineyardBlockReportService test completed!"
