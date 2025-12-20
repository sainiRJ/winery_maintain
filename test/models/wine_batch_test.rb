require "test_helper"

class WineBatchTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_admin)
  end

  test "terminal_state? returns true for bottled and blended" do
    [ :bottled, :blended ].each do |state|
      wine_batch = @team.wine_batches.create!(
        name: "Test Batch #{state}",
        state: :fermentation,
        current_volume_liters: 600
      )
      wine_batch.update!(state:)
      assert wine_batch.terminal_state?
    end
  end

  test "can find source batches through blend associations" do
    # Create source batches
    cab = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "post_fermentation",
      current_volume_liters: 600
    )

    merlot = @team.wine_batches.create!(
      name: "2024 Merlot",
      state: "post_fermentation",
      current_volume_liters: 400
    )

    # Set up vessels (required by blending service)
    @team.vessels.create!(
      name: "Tank 1",
      vessel_type: "fermentation_tank",
      capacity_liters: 1000,
      current_wine_batch: cab
    )

    @team.vessels.create!(
      name: "Tank 2",
      vessel_type: "fermentation_tank",
      capacity_liters: 1000,
      current_wine_batch: merlot
    )

    destination_vessel = @team.vessels.create!(
      name: "Blend Tank",
      vessel_type: "fermentation_tank",
      capacity_liters: 2000
    )

    # Create blend through service
    service = BlendingService.new
    result = service.create_blend(
      BlendingService::Input.new(
        user: @user,
        team: @team,
        name: "Cab/Merlot Blend",
        source_batches: [ cab, merlot ],
        source_volumes: [ 600, 400 ],
        destination_vessels: [ destination_vessel ]
      )
    )

    blend_batch = result.wine_batch

    # Verify destination can be traversed to from source batches
    assert_equal blend_batch, cab.resulting_blend
    assert_equal blend_batch, merlot.resulting_blend

    # Verify source batches are associated with the blend
    assert_equal 2, blend_batch.source_batches.count
    assert_includes blend_batch.source_batches, cab
    assert_includes blend_batch.source_batches, merlot

    # Verify bidirectional associations
    assert_equal blend_batch.originating_blending_event, cab.resulting_blending_event
    assert_equal blend_batch.originating_blending_event, merlot.resulting_blending_event

    # Verify volumes through the contributions association
    cab_contribution = blend_batch.source_batch_contributions.find_by(wine_batch: cab)
    assert_equal 600, cab_contribution.source_volume_liters

    merlot_contribution = blend_batch.source_batch_contributions.find_by(wine_batch: merlot)
    assert_equal 400, merlot_contribution.source_volume_liters
  end

  test "can create and update assessments" do
    wine_batch = @team.wine_batches.create!(
      name: "Assessment Test Batch",
      state: "aging",
      current_volume_liters: 500
    )

    # Initially no assessment
    assert_nil wine_batch.assessment

    # Test update_assessment method
    wine_batch.update_assessment(
      status: "attention",
      text: "pH levels are rising; consider acid addition"
    )
    wine_batch.reload

    # Test assessment is created correctly
    assert_not_nil wine_batch.assessment
    assert_equal "attention", wine_batch.assessment.status
    assert_equal "pH levels are rising; consider acid addition", wine_batch.assessment.content
    assert_not_nil wine_batch.assessment.assessed_at

    # Test creating another assessment
    wine_batch.update_assessment(
      status: "urgent",
      text: "Critical pH levels detected!"
    )
    wine_batch.reload

    assert_equal "urgent", wine_batch.assessment.status
    assert_equal "Critical pH levels detected!", wine_batch.assessment.content

    # Test partial updates
    orig_content = wine_batch.assessment.content
    orig_time = wine_batch.assessment.assessed_at
    wine_batch.update_assessment(status: "ok")
    wine_batch.reload

    assert_equal "ok", wine_batch.assessment.status
    assert_equal orig_content, wine_batch.assessment.content
    assert_not_equal orig_time, wine_batch.assessment.assessed_at

    # Test helper methods
    assert wine_batch.assessment.ok?
    assert_not wine_batch.assessment.attention?
    assert_not wine_batch.assessment.urgent?

    # Test multiple assessments
    assert_equal 3, wine_batch.assessments.count
    assert_equal "ok", wine_batch.assessments.recent.first.status
    assert_equal "urgent", wine_batch.assessments.order(:assessed_at).second.status
    assert_equal "attention", wine_batch.assessments.order(:assessed_at).first.status
  end
end
