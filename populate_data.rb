#!/usr/bin/env ruby

# Simple script to populate test data
puts "=" * 80
puts "POPULATING DATABASE WITH COMPREHENSIVE TEST DATA"
puts "=" * 80

# Find existing teams - use the first available team
teams = Team.all
if teams.empty?
  puts "No teams found. Creating a test team..."
  team = Team.create!(
    name: "Test Team"
  )
  puts "✅ Created team: #{team.name} (ID: #{team.id})"
else
  puts "Found #{teams.count} existing team(s). Using the first team for test data."
  team = teams.first
  puts "✅ Using existing team: #{team.name} (ID: #{team.id})"
end

# Find or create test user
user = User.find_by(email: "test@infolyze.com")
if user.nil?
  puts "Creating test user..."
  user = User.create!(
    name: "Test Winemaker",
    email: "test@infolyze.com"
  )
  puts "✅ Created user: #{user.name} (ID: #{user.id})"
else
  puts "Using existing user: #{user.name} (ID: #{user.id})"
end

# Ensure user is a member of the team
team_membership = team.team_memberships.find_by(user: user)
if team_membership.nil?
  puts "Adding user to team..."
  team.team_memberships.create!(user: user, role: "member")
  puts "✅ Added user to team with member role"
else
  puts "User already has team membership with role: #{team_membership.role}"
end

# Create wine profiles first (required for bottling lots)
puts ""
puts "Creating wine profiles..."
wine_profiles = []
5.times do |i|
  wine_profile = team.wine_profiles.create!(
    name: "Test Wine Profile #{i + 1}",
    description: "Test wine profile for comprehensive testing",
    target_alcohol_percentage: 13.5 + (i * 0.5),
    target_ph: 3.4 + (i * 0.1),
    target_total_acidity_g_per_l: 6.0 + (i * 0.2),
    target_residual_sugar_g_per_l: 2.0 + (i * 0.5),
    target_tannin_level: "medium",
    target_body: "medium",
    target_oak_influence: "medium",
    target_aging_months: 12 + (i * 6),
    target_case_production: 100 + (i * 50)
  )
  wine_profiles << wine_profile
  puts "✅ Created wine profile: #{wine_profile.name}"
end

# Create vineyard blocks (10 different varieties)
puts ""
puts "Creating vineyard blocks..."
vineyard_blocks = []
varieties = [
  "Cabernet Sauvignon", "Merlot", "Pinot Noir", "Chardonnay", "Sauvignon Blanc",
  "Syrah", "Zinfandel", "Malbec", "Petit Verdot", "Cabernet Franc"
]

varieties.each_with_index do |variety, index|
  vineyard_block = team.vineyard_blocks.create!(
    name: "#{variety} Block #{index + 1}",
    variety: variety,
    grower: "Test Vineyards",
    sub_ava: "Napa Valley",
    soil_type: "Gravelly loam"
  )
  vineyard_blocks << vineyard_block
  puts "✅ Created vineyard block: #{vineyard_block.name}"
end

# Create vessels (10 vessels - 5 oak barrels, 5 fermentation tanks)
puts ""
puts "Creating vessels..."
vessels = []

# Oak barrels
5.times do |i|
  vessel = team.vessels.create!(
    name: "Oak Barrel #{i + 1}",
    vessel_type: "oak_barrel",
    capacity_liters: 225,
    can_ferment: false,
    can_store: true,
    properties: {
      "oak_type" => "French",
      "cooper" => "Test Cooperage",
      "toast_level" => "medium"
    }
  )
  vessels << vessel
  puts "✅ Created vessel: #{vessel.name} (#{vessel.vessel_type})"
end

# Fermentation tanks
5.times do |i|
  vessel = team.vessels.create!(
    name: "Fermentation Tank #{i + 1}",
    vessel_type: "fermentation_tank",
    capacity_liters: 1000 + (i * 500),
    can_ferment: true,
    can_store: true,
    properties: {
      "tank_type" => "Stainless Steel",
      "cooling_system" => "Jacketed"
    }
  )
  vessels << vessel
  puts "✅ Created vessel: #{vessel.name} (#{vessel.vessel_type})"
end

# Create wine batches for each state (6 states, 10 batches total)
puts ""
puts "Creating wine batches..."
wine_batches = []

# Wine batch states: pre_fermentation, fermentation, post_fermentation, aging, bottled, blended
states = [ "pre_fermentation", "fermentation", "post_fermentation", "aging", "bottled", "blended" ]

# Create 10 wine batches with different states
10.times do |i|
  state = states[i % states.length]
  wine_batch = team.wine_batches.create!(
    name: "Test Wine Batch #{i + 1} - #{state.humanize}",
    state: state,
    current_volume_liters: 800 + (i * 100),
    wine_profile: wine_profiles[i % wine_profiles.length]
  )
  wine_batches << wine_batch
  puts "✅ Created wine batch: #{wine_batch.name} (State: #{wine_batch.state})"
end

# Create intake events for wine batches
puts ""
puts "Creating intake events..."
wine_batches.each_with_index do |wine_batch, index|
  intake_event = IntakeEvent.create!(
    user: user,
    vineyard_block: vineyard_blocks[index % vineyard_blocks.length],
    wine_batch: wine_batch,
    vintage_year: 2024,
    quantity_kg: 1000 + (index * 100),
    quantity_liters: 800 + (index * 100),
    intake_at: (10 - index).days.ago
  )

  # Add vessels to intake event through join table
  intake_event.vessels << vessels[index % vessels.length]
  puts "✅ Created intake event for #{wine_batch.name}"
end

# Create measurements (10 measurements per wine batch with different measurement types)
puts ""
puts "Creating measurements..."
measurement_types = [
  "ph", "titratable_acidity", "alcohol_percentage", "brix", "residual_sugar",
  "total_acidity", "free_so2", "total_so2", "temperature_celsius", "volatile_acidity"
]

wine_batches.each_with_index do |wine_batch, batch_index|
  10.times do |measurement_index|
    # Create realistic measurement values based on wine batch state
    measurements = {}

    case wine_batch.state
    when "pre_fermentation"
      measurements = {
        "ph" => 3.5 + (measurement_index * 0.1),
        "brix" => 22.0 + (measurement_index * 0.5),
        "temperature_celsius" => 20.0 + (measurement_index * 0.5),
        "titratable_acidity" => 6.0 + (measurement_index * 0.2)
      }
    when "fermentation"
      measurements = {
        "ph" => 3.3 + (measurement_index * 0.1),
        "brix" => 15.0 - (measurement_index * 1.0),
        "alcohol_percentage" => 8.0 + (measurement_index * 0.8),
        "temperature_celsius" => 25.0 + (measurement_index * 0.5)
      }
    when "post_fermentation"
      measurements = {
        "ph" => 3.4 + (measurement_index * 0.1),
        "residual_sugar" => 2.0 + (measurement_index * 0.5),
        "alcohol_percentage" => 13.0 + (measurement_index * 0.2),
        "total_acidity" => 5.5 + (measurement_index * 0.1)
      }
    when "aging"
      measurements = {
        "ph" => 3.6 + (measurement_index * 0.1),
        "free_so2" => 30.0 + (measurement_index * 2.0),
        "total_so2" => 80.0 + (measurement_index * 5.0),
        "volatile_acidity" => 0.3 + (measurement_index * 0.02)
      }
    when "bottled"
      measurements = {
        "ph" => 3.5 + (measurement_index * 0.1),
        "free_so2" => 25.0 + (measurement_index * 2.0),
        "total_so2" => 75.0 + (measurement_index * 5.0),
        "volatile_acidity" => 0.4 + (measurement_index * 0.02)
      }
    when "blended"
      measurements = {
        "ph" => 3.6 + (measurement_index * 0.1),
        "alcohol_percentage" => 13.5 + (measurement_index * 0.1),
        "total_acidity" => 5.8 + (measurement_index * 0.1),
        "free_so2" => 35.0 + (measurement_index * 2.0)
      }
    end

    measurement = team.measurements.create!(
      measurable: wine_batch,
      user: user,
      measured_at: (10 - measurement_index).days.ago,
      measurements: measurements,
      notes: "Test measurement #{measurement_index + 1} for #{wine_batch.name}"
    )
  end
  puts "✅ Created 10 measurements for #{wine_batch.name}"
end

# Create wine batch assessments (10 assessments with different statuses)
puts ""
puts "Creating wine batch assessments..."
assessment_statuses = [ "ok", "attention", "urgent" ]

wine_batches.each_with_index do |wine_batch, index|
  assessment = wine_batch.wine_batch_assessments.create!(
    user: user,
    assessed_at: (10 - index).days.ago,
    status: assessment_statuses[index % assessment_statuses.length],
    content: "Test assessment #{index + 1} for #{wine_batch.name}. This is a comprehensive assessment of the wine batch status and conditions."
  )
  puts "✅ Created assessment for #{wine_batch.name} (Status: #{assessment.status})"
end

# Create work orders (10 work orders with different types and statuses)
puts ""
puts "Creating work orders..."
work_order_types = [
  "WorkOrders::TransferWineBatchWorkOrder",
  "WorkOrders::BottleWineBatchWorkOrder",
  "WorkOrders::VineyardBlockWorkOrder",
  "WorkOrders::VesselMaintenanceWorkOrder",
  "WorkOrders::GenericWorkOrder",
  "WorkOrders::MeasurementWorkOrder",
  "WorkOrders::AdditiveWorkOrder",
  "WorkOrders::SensoryEvaluationWorkOrder"
]
work_order_statuses = [ "pending", "in_progress", "completed", "cancelled" ]

10.times do |i|
  work_order_type = work_order_types[i % work_order_types.length]
  status = work_order_statuses[i % work_order_statuses.length]

  # Set completer for completed work orders
  completer = status == "completed" ? user : nil

  # Choose appropriate workable based on work order type
  workable = case work_order_type
  when "WorkOrders::VineyardBlockWorkOrder"
    vineyard_blocks[i % vineyard_blocks.length]
  when "WorkOrders::VesselMaintenanceWorkOrder"
    vessels[i % vessels.length]
  when "WorkOrders::MeasurementWorkOrder"
    # Measurement work orders can be for wine batches, vineyard blocks, or vessels
    case i % 3
    when 0
      wine_batches[i % wine_batches.length]
    when 1
      vineyard_blocks[i % vineyard_blocks.length]
    when 2
      vessels[i % vessels.length]
    end
  else
    # Default to wine batches for other types
    wine_batches[i % wine_batches.length]
  end

  work_order = WorkOrder.create!(
    workable: workable,
    team: team,
    creator: user,
    assignee: user,
    completer: completer,
    type: work_order_type,
    status: status,
    title: "Test Work Order #{i + 1} - #{work_order_type.demodulize.underscore.humanize}",
    description: "Test work order for #{work_order_type.demodulize.underscore}",
    target_date: (i + 1).days.from_now,
    created_at: i.days.ago,
    completion_date: status == "completed" ? (i - 1).days.ago : nil
  )
  puts "✅ Created work order: #{work_order.title} (Status: #{work_order.status})"
end

# Create wine batch issues (10 issues with different severities and statuses)
puts ""
puts "Creating wine batch issues..."
issue_severities = [ "low", "attention", "urgent" ]
issue_statuses = [ "open", "resolved", "superseded" ]

10.times do |i|
  severity = issue_severities[i % issue_severities.length]
  issue_status = issue_statuses[i % issue_statuses.length]
  wine_batch = wine_batches[i % wine_batches.length]
  assessment = wine_batch.wine_batch_assessments.first

  issue = wine_batch.wine_batch_issues.create!(
    description: "Test issue #{i + 1} - #{severity} severity issue for #{wine_batch.name}",
    severity: severity,
    issue_status: issue_status,
    created_by_assessment: assessment,
    created_at: (10 - i).days.ago,
    resolved_at: issue_status == "resolved" ? (5 - i).days.ago : nil,
    resolution_reason: issue_status == "resolved" ? "Issue resolved through test intervention" : nil,
    resolution_evidence: issue_status == "resolved" ? "Test evidence showing resolution" : nil
  )
  puts "✅ Created issue: #{issue.description} (Severity: #{issue.severity}, Status: #{issue.issue_status})"
end

# Create sensory evaluations (10 evaluations)
puts ""
puts "Creating sensory evaluations..."
wine_batches.each_with_index do |wine_batch, index|
  sensory_evaluation = team.sensory_evaluations.create!(
    evaluable: wine_batch,
    user: user,
    evaluated_at: (10 - index).days.ago,
    evaluations: {
      "smell" => "Test aroma notes for #{wine_batch.name}",
      "taste" => "Test flavor profile for #{wine_batch.name}",
      "touch" => "Test mouthfeel for #{wine_batch.name}",
      "appearance" => "Test visual characteristics for #{wine_batch.name}"
    },
    notes: "Test sensory evaluation #{index + 1} for #{wine_batch.name}"
  )
  puts "✅ Created sensory evaluation for #{wine_batch.name}"
end

# Create transfer events (10 transfer events)
puts ""
puts "Creating transfer events..."
wine_batches.each_with_index do |wine_batch, index|
  next if wine_batch.state == "bottled" || wine_batch.state == "blended"

  transfer_event = wine_batch.transfer_events.create!(
    user: user,
    old_wine_batch_state: wine_batch.state,
    new_wine_batch_state: states[(states.index(wine_batch.state) + 1) % states.length],
    input_liters: wine_batch.current_volume_liters,
    output_liters: wine_batch.current_volume_liters * 0.95,
    transferred_at: (5 - index).days.ago,
    notes: "Test transfer event #{index + 1} for #{wine_batch.name}"
  )

  # Add vessels to transfer event through join table with roles
  source_vessel = vessels[index % vessels.length]
  dest_vessel = vessels[(index + 1) % vessels.length]

  transfer_event.transfer_event_vessels.create!(vessel: source_vessel, role: "source")
  transfer_event.transfer_event_vessels.create!(vessel: dest_vessel, role: "destination")

  puts "✅ Created transfer event for #{wine_batch.name}"
end

# Create bottling lots for bottled wine batches
puts ""
puts "Creating bottling lots..."
bottled_batches = wine_batches.select { |wb| wb.state == "bottled" }
bottled_batches.each_with_index do |wine_batch, index|
  bottling_lot = team.bottling_lots.create!(
    name: "Test Lot #{index + 1} - #{wine_batch.name}",
    bottle_capacity_ml: 750,
    bottle_count: 600 + (index * 50),
    wine_profile: wine_batch.wine_profile
  )

  # Create bottling event
  bottling_event = BottlingEvent.create!(
    wine_batch: wine_batch,
    bottling_lot: bottling_lot,
    user: user,
    bottled_at: (3 - index).days.ago
  )
  puts "✅ Created bottling event and lot for #{wine_batch.name}"
end

puts ""
puts "=" * 80
puts "MIGRATION COMPLETE!"
puts "=" * 80
puts "Final database counts:"
puts "Teams: #{Team.count}"
puts "Users: #{User.count}"
puts "WineProfiles: #{WineProfile.count}"
puts "VineyardBlocks: #{VineyardBlock.count}"
puts "Vessels: #{Vessel.count}"
puts "WineBatches: #{WineBatch.count}"
puts "Measurements: #{Measurement.count}"
puts "WorkOrders: #{WorkOrder.count}"
puts "WineBatchAssessments: #{WineBatchAssessment.count}"
puts "WineBatchIssues: #{WineBatchIssue.count}"
puts "SensoryEvaluations: #{SensoryEvaluation.count}"
puts "TransferEvents: #{TransferEvent.count}"
puts "BottlingEvents: #{BottlingEvent.count}"
puts "BottlingLots: #{BottlingLot.count}"
puts ""

# Show sample data for verification
puts "Sample data verification:"
puts "Wine Batch States: #{wine_batches.map(&:state).uniq}"
puts "Work Order Statuses: #{WorkOrder.pluck(:status).uniq}"
puts "Assessment Statuses: #{WineBatchAssessment.pluck(:status).uniq}"
puts "Issue Severities: #{WineBatchIssue.pluck(:severity).uniq}"
puts "Issue Statuses: #{WineBatchIssue.pluck(:issue_status).uniq}"
puts "Vessel Types: #{Vessel.pluck(:vessel_type).uniq}"
puts ""

puts "✅ Migration complete! Test data has been added to the existing team."
