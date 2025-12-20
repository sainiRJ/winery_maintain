require "test_helper"

class WineBatchReportServiceTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_admin)

    # Create two source vineyards
    @cab_block = @team.vineyard_blocks.create!(
      name: "Block A - Cabernet",
      variety: "Cabernet Sauvignon",
      grower: "Smith Vineyards",
      sub_ava: "Rutherford",
      soil_type: "Gravelly loam"
    )

    @merlot_block = @team.vineyard_blocks.create!(
      name: "Block B - Merlot",
      variety: "Merlot",
      grower: "Johnson Estate",
      sub_ava: "St. Helena",
      soil_type: "Clay loam"
    )

    # Create vessels
    @tank1 = @team.vessels.create!(
      name: "Tank 1",
      vessel_type: "fermentation_tank",
      capacity_liters: 1000,
      can_ferment: true,
      can_store: true
    )

    @tank2 = @team.vessels.create!(
      name: "Tank 2",
      vessel_type: "fermentation_tank",
      capacity_liters: 1000,
      can_ferment: true,
      can_store: true
    )

    @blend_tank = @team.vessels.create!(
      name: "Blend Tank",
      vessel_type: "fermentation_tank",
      capacity_liters: 2000,
      can_blend: true,
      can_store: true
    )

    # Create wine profile
    @profile = @team.wine_profiles.create!(
      name: "Reserve Blend",
      target_alcohol_percentage: 14.5,
      target_ph: 3.6,
      target_body: "full",
      target_tannin_level: "high"
    )

    # Step 1: Create Cab batch with intake
    @cab_batch = @team.wine_batches.create!(
      name: "2024 Cabernet",
      state: "fermentation",
      current_volume_liters: 600
    )

    IntakeEvent.create!(
      user: @user,
      vineyard_block: @cab_block,
      wine_batch: @cab_batch,
      vintage_year: 2024,
      quantity_kg: 800,
      quantity_liters: 600,
      vessels: [ @tank1 ],
      intake_at: 2.days.ago
    )

    # Step 2: Create Merlot batch with intake
    @merlot_batch = @team.wine_batches.create!(
      name: "2024 Merlot",
      state: "fermentation",
      current_volume_liters: 400
    )

    IntakeEvent.create!(
      user: @user,
      vineyard_block: @merlot_block,
      wine_batch: @merlot_batch,
      vintage_year: 2024,
      quantity_kg: 600,
      quantity_liters: 400,
      vessels: [ @tank2 ],
      intake_at: 1.day.ago
    )

    # Step 3: Add measurements to source batches
    @cab_measurement = @team.measurements.create!(
      wine_batch: @cab_batch,
      user: @user,
      measured_at: 2.days.ago,
      measurements: {
        "ph" => 3.7,
        "alcohol_percentage" => 14.2
      }
    )

    @merlot_measurement = @team.measurements.create!(
      wine_batch: @merlot_batch,
      user: @user,
      measured_at: 2.days.ago,
      measurements: {
        "ph" => 3.5,
        "alcohol_percentage" => 13.8
      }
    )

    # Step 4: Create transfer events to post-fermentation
    cab_transfer = TransferEvent.create!(
      user: @user,
      wine_batch: @cab_batch,
      old_wine_batch_state: "fermentation",
      new_wine_batch_state: "post_fermentation",
      transferred_at: 1.day.ago,
      input_liters: 600,
      output_liters: 595,
      notes: "Completed fermentation"
    )
    cab_transfer.transfer_event_vessels.create!(vessel: @tank1, role: "source")
    cab_transfer.transfer_event_vessels.create!(vessel: @tank1, role: "destination")

    merlot_transfer = TransferEvent.create!(
      user: @user,
      wine_batch: @merlot_batch,
      old_wine_batch_state: "fermentation",
      new_wine_batch_state: "post_fermentation",
      transferred_at: 1.day.ago,
      input_liters: 400,
      output_liters: 395,
      notes: "Completed fermentation"
    )
    merlot_transfer.transfer_event_vessels.create!(vessel: @tank2, role: "source")
    merlot_transfer.transfer_event_vessels.create!(vessel: @tank2, role: "destination")

    # Step 5: Create blended batch
    @blend_batch = @team.wine_batches.create!(
      name: "2024 Reserve Blend",
      state: "post_fermentation",
      current_volume_liters: 990,
      wine_profile: @profile
    )

    # Create blending event
    @blend_event = BlendingEvent.create!(
      user: @user,
      wine_batch: @blend_batch,
      output_liters: 990,
      blended_at: Time.current
    )

    # Add source contributions
    @blend_event.blending_event_batches.create!(
      wine_batch: @cab_batch,
      source_volume_liters: 595
    )
    @blend_event.blending_event_batches.create!(
      wine_batch: @merlot_batch,
      source_volume_liters: 395
    )

    # Assign blend tank
    @blend_tank.update!(current_wine_batch: @blend_batch)

    # Update source batch states
    @cab_batch.update!(state: "blended", current_volume_liters: 0)
    @merlot_batch.update!(state: "blended", current_volume_liters: 0)

    # Step 6: Add measurement to blended batch
    @blend_measurement = @team.measurements.create!(
      wine_batch: @blend_batch,
      user: @user,
      measured_at: Time.current,
      measurements: {
        "ph" => 3.6,
        "alcohol_percentage" => 14.0,
        "total_acidity" => 6.2
      },
      notes: "Final blend measurements"
    )
  end

  test "generates report for blended batch" do
    report = WineBatchReportService.generate(@blend_batch)

    # Check basic information is present
    assert_match(/WINE BATCH REPORT: 2024 Reserve Blend/, report)
    assert_match(/State: post_fermentation/, report)
    assert_match(/Current volume: 990.0 liters/, report)
    assert_match(/Wine profile: Reserve Blend/, report)

    # Check source information
    assert_match(/SOURCE INFORMATION/, report)
    assert_match(/This is a blend of the following vineyard sources:/, report)
    assert_match(/Block A - Cabernet \(60.1%\)/, report)
    assert_match(/Block B - Merlot \(39.9%\)/, report)
    assert_match(/Variety: Cabernet Sauvignon/, report)
    assert_match(/Variety: Merlot/, report)
    assert_match(/Grower: Smith Vineyards/, report)
    assert_match(/Grower: Johnson Estate/, report)

    # Check events chronology
    assert_match(/CHRONOLOGY OF EVENTS/, report)

    # Should have a blending event
    assert_match(/Blended From/, report)
    assert_match(/Sources: 2024 Cabernet, 2024 Merlot/, report)
    assert_match(/Total volume: 990.0 liters/, report)

    # Check measurements
    assert_match(/MEASUREMENTS/, report)
    assert_match(/Measured by #{@user.name}/, report)
    assert_match(/pH level: 3.6 pH/, report)
    assert_match(/Alcohol by volume: 14.0 %/, report)
    assert_match(/Total acidity: 6.2 g\/L/, report)
    assert_match(/Final blend measurements/, report)
  end
end
