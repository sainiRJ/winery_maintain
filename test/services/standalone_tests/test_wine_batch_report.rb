#!/usr/bin/env ruby

# Simple test script for WineBatchReportService
# Run with: ruby test_wine_batch_report.rb

require_relative "config/environment"

puts "Testing WineBatchReportService..."
puts "=" * 50

# Create test data without fixtures
team = Team.create!(name: "Test Team")
user = User.create!(email: "test@example.com", name: "Test User")
team_membership = TeamMembership.create!(team: team, user: user, role: "admin")

# Create wine profile
profile = WineProfile.create!(
  team: team,
  name: "Test Profile",
  target_alcohol_percentage: 14.5,
  target_ph: 3.6,
  target_body: "full",
  target_tannin_level: "high"
)

# Create vessels
tank1 = Vessel.create!(
  team: team,
  name: "Test Tank 1",
  vessel_type: "fermentation_tank",
  capacity_liters: 1000,
  can_ferment: true,
  can_store: true
)

tank2 = Vessel.create!(
  team: team,
  name: "Test Tank 2",
  vessel_type: "fermentation_tank",
  capacity_liters: 1000,
  can_ferment: true,
  can_store: true
)

# Create vineyard blocks
cab_block = VineyardBlock.create!(
  team: team,
  name: "Cabernet Block",
  variety: "Cabernet Sauvignon",
  grower: "Test Grower",
  sub_ava: "Test AVA",
  soil_type: "Test Soil"
)

merlot_block = VineyardBlock.create!(
  team: team,
  name: "Merlot Block",
  variety: "Merlot",
  grower: "Test Grower 2",
  sub_ava: "Test AVA 2",
  soil_type: "Test Soil 2"
)

# Create source wine batches
cab_batch = WineBatch.create!(
  team: team,
  name: "2024 Cabernet",
  state: "post_fermentation",
  current_volume_liters: 600
)

merlot_batch = WineBatch.create!(
  team: team,
  name: "2024 Merlot",
  state: "post_fermentation",
  current_volume_liters: 400
)

# Create intake events
IntakeEvent.create!(
  user: user,
  vineyard_block: cab_block,
  wine_batch: cab_batch,
  vintage_year: 2024,
  quantity_kg: 800,
  quantity_liters: 600,
  vessels: [ tank1 ],
  intake_at: 2.days.ago
)

IntakeEvent.create!(
  user: user,
  vineyard_block: merlot_block,
  wine_batch: merlot_batch,
  vintage_year: 2024,
  quantity_kg: 600,
  quantity_liters: 400,
  vessels: [ tank2 ],
  intake_at: 1.day.ago
)

# Create measurements
Measurement.create!(
  team: team,
  wine_batch: cab_batch,
  user: user,
  measured_at: 2.days.ago,
  measurements: {
    "ph" => 3.7,
    "alcohol_percentage" => 14.2
  }
)

Measurement.create!(
  team: team,
  wine_batch: merlot_batch,
  user: user,
  measured_at: 2.days.ago,
  measurements: {
    "ph" => 3.5,
    "alcohol_percentage" => 13.8
  }
)

# Create blended batch
blend_batch = WineBatch.create!(
  team: team,
  name: "2024 Reserve Blend",
  state: "post_fermentation",
  current_volume_liters: 990,
  wine_profile: profile
)

# Create blending event
blend_event = BlendingEvent.create!(
  user: user,
  wine_batch: blend_batch,
  output_liters: 990,
  blended_at: Time.current
)

# Add source contributions
blend_event.blending_event_batches.create!(
  wine_batch: cab_batch,
  source_volume_liters: 595
)
blend_event.blending_event_batches.create!(
  wine_batch: merlot_batch,
  source_volume_liters: 395
)

# Update source batch states
cab_batch.update!(state: "blended", current_volume_liters: 0)
merlot_batch.update!(state: "blended", current_volume_liters: 0)

# Add measurement to blended batch
Measurement.create!(
  team: team,
  wine_batch: blend_batch,
  user: user,
  measured_at: Time.current,
  measurements: {
    "ph" => 3.6,
    "alcohol_percentage" => 14.0,
    "total_acidity" => 6.2
  },
  notes: "Final blend measurements"
)

# Create some work orders to test work order inclusion
WorkOrder.create!(
  team: team,
  creator: user,
  workable: blend_batch,
  type: "WorkOrders::MeasurementWorkOrder",
  title: "Take pH and SO2 measurements",
  description: "Measure pH and SO2 levels before bottling",
  target_date: 1.week.from_now,
  status: "pending",
  details: {
    "required_measurements" => [ "ph", "free_so2" ]
  }
)

WorkOrder.create!(
  team: team,
  creator: user,
  workable: blend_batch,
  type: "WorkOrders::AdditiveWorkOrder",
  title: "Add SO2",
  description: "Add SO2 to prevent oxidation",
  target_date: 2.days.from_now,
  status: "pending",
  details: {
    "additive_type" => "so2",
    "additive_unit" => "mg/L",
    "additive_amount" => 50
  }
)

WorkOrder.create!(
  team: team,
  creator: user,
  workable: blend_batch,
  type: "WorkOrders::SensoryEvaluationWorkOrder",
  title: "Sensory evaluation",
  description: "Evaluate taste and aroma",
  target_date: 3.days.from_now,
  status: "pending",
  details: {
    "taste" => "Medium body, balanced acidity",
    "smell" => "Fruity with hints of vanilla",
    "appearance" => "Deep ruby color",
    "touch" => "Smooth tannins"
  }
)

puts "Test data created successfully!"
puts ""

# Test the WineBatchReportService
puts "Generating report for blended batch..."
puts "-" * 30

report = WineBatchReportService.generate(blend_batch)
puts report

puts ""
puts "=" * 50
puts "Testing complete!"

# Clean up test data
puts "Cleaning up test data..."
[ blend_batch, cab_batch, merlot_batch, cab_block, merlot_block, tank1, tank2, profile, team_membership, user, team ].each(&:destroy)
puts "Cleanup complete!"
