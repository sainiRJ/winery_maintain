require "test_helper"

class BlendingServiceTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_admin)

    # Create source batches
    @cab_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "post_fermentation",
      current_volume_liters: 600
    )

    @merlot_batch = @team.wine_batches.create!(
      name: "2024 Merlot",
      state: "post_fermentation",
      current_volume_liters: 400
    )

    # Set up source vessels (occupied by our batches)
    @cab_vessel = vessels(:team_one_tank)
    @cab_vessel.update!(current_wine_batch: @cab_batch)

    @merlot_vessel = vessels(:team_one_tank).dup
    @merlot_vessel.name = "Tank A-2"
    @merlot_vessel.current_wine_batch = @merlot_batch
    @merlot_vessel.save!

    # Empty vessel for destination
    @destination_vessel = vessels(:team_one_french_barrel)
    @destination_vessel.update!(current_wine_batch: nil)

    @service = BlendingService.new
    @valid_input = BlendingService::Input.new(
      user: @user,
      team: @team,
      name: "2024 Cab/Merlot Blend",
      source_batches: [ @cab_batch, @merlot_batch ],
      source_volumes: [ 600, 400 ],  # 60/40 Cab/Merlot blend
      destination_vessels: [ @destination_vessel ],
      notes: "Test blend"
    )
  end

  test "creates blend with valid input" do
    assert_difference [
      "WineBatch.count",
      "BlendingEvent.count"
    ], 1 do
      assert_difference "BlendingEventBatch.count", 2 do
        result = @service.create_blend(@valid_input)

        # Check new wine batch
        assert_equal @team, result.wine_batch.team
        assert_equal "post_fermentation", result.wine_batch.state
        assert_equal "2024 Cab/Merlot Blend", result.wine_batch.name

        # Check blending event
        assert_equal 1000, result.blending_event.output_liters # 600 + 400
        assert_equal "Test blend", result.blending_event.notes
        assert_in_delta Time.current, result.blending_event.blended_at, 1.second

        # Check source batch contributions
        contributions = result.blending_event.blending_event_batches
        cab_contribution = contributions.find_by(wine_batch: @cab_batch)
        assert_equal 600, cab_contribution.source_volume_liters

        merlot_contribution = contributions.find_by(wine_batch: @merlot_batch)
        assert_equal 400, merlot_contribution.source_volume_liters

        # Check vessel reassignments
        [ @cab_vessel, @merlot_vessel ].each do |vessel|
          vessel.reload
          assert_nil vessel.current_wine_batch,
            "Source vessel #{vessel.name} should be empty"
        end

        @destination_vessel.reload
        assert_equal result.wine_batch, @destination_vessel.current_wine_batch

        # Check source batches marked as blended and zeroed
        [ @cab_batch, @merlot_batch ].each do |batch|
          batch.reload
          assert_equal "blended", batch.state
          assert_equal 0, batch.current_volume_liters
        end
      end
    end
  end

  test "accepts custom blend timestamp" do
    custom_time = 1.hour.ago
    input = @valid_input.dup
    input.blended_at = custom_time

    result = @service.create_blend(input)
    assert_in_delta custom_time, result.blending_event.blended_at, 1.second
  end

  test "requires at least two source batches" do
    input = @valid_input.dup
    input.source_batches = [ @cab_batch ]
    input.source_volumes = [ 1000 ]

    error = assert_raises(ArgumentError) do
      @service.create_blend(input)
    end
    assert_match(/two source batches required/, error.message)
  end

  test "validates source batches belong to same team" do
    other_team = teams(:team_two)
    other_batch = other_team.wine_batches.create!(
      name: "Other Team Batch",
      state: "post_fermentation",
      current_volume_liters: 600
    )

    input = @valid_input.dup
    input.source_batches = [ @cab_batch, other_batch ]

    error = assert_raises(ArgumentError) do
      @service.create_blend(input)
    end
    assert_match(/belongs to a different team/, error.message)
  end

  test "validates destination vessels belong to same team" do
    other_team = teams(:team_two)
    other_vessel = vessels(:team_two_tank)
    assert_equal other_team, other_vessel.team

    input = @valid_input.dup
    input.destination_vessels = [ other_vessel ]

    error = assert_raises(ArgumentError) do
      @service.create_blend(input)
    end
    assert_match(/belongs to a different team/, error.message)
  end

  test "validates destination vessels are empty" do
    occupied_vessel = vessels(:team_one_tank).dup
    occupied_vessel.name = "Tank A-3"
    occupied_vessel.current_wine_batch = @team.wine_batches.create!(
      name: "Other Batch",
      state: "aging",
      current_volume_liters: 600
    )
    occupied_vessel.save!

    input = @valid_input.dup
    input.destination_vessels = [ occupied_vessel ]

    error = assert_raises(ArgumentError) do
      @service.create_blend(input)
    end
    assert_match(/already in use/, error.message)
  end

  test "validates source volumes" do
    input = @valid_input.dup
    input.source_volumes = [ -100, 500 ]

    error = assert_raises(ArgumentError) do
      @service.create_blend(input)
    end
    assert_match(/Invalid volume/, error.message)
  end

  test "prevents blending batches with wine profiles" do
    @cab_batch.update!(wine_profile: wine_profiles(:team_one_cab_profile))

    error = assert_raises(ArgumentError) do
      @service.create_blend(@valid_input)
    end
    assert_match(/has an attached profile/, error.message)
  end

  test "prevents blending terminal state batches" do
    @cab_batch.update!(state: :bottled)

    error = assert_raises(ArgumentError) do
      @service.create_blend(@valid_input)
    end
    assert_match(/in terminal state/, error.message)
  end

  test "completes associated work order" do
    work_order = @team.work_orders.create!(
      type: WorkOrders::GenericWorkOrder.name,
      title: "Create blend",
      description: "Blend Cab and Merlot",
      target_date: 1.day.from_now,
      status: "pending",
      creator: @user
    )

    input = @valid_input.dup
    input.work_order = work_order

    @service.create_blend(input)

    work_order.reload
    assert_equal "completed", work_order.status
    assert_equal @user, work_order.completer
  end

  test "maintains transaction integrity on error" do
    input = @valid_input.dup
    input.source_volumes = [ -100, 500 ]

    assert_no_difference [
      "WineBatch.count",
      "BlendingEvent.count",
      "BlendingEventBatch.count"
    ] do
      assert_raises(ArgumentError) do
        @service.create_blend(input)
      end
    end

    # Verify source batch volumes weren't modified
    assert_equal 600, @cab_batch.reload.current_volume_liters
    assert_equal 400, @merlot_batch.reload.current_volume_liters

    # Verify source vessels weren't modified
    [ @cab_vessel, @merlot_vessel ].each do |vessel|
      vessel.reload
      assert_equal vessel.name.include?("A-1") ? @cab_batch : @merlot_batch,
        vessel.current_wine_batch,
        "Source vessel #{vessel.name} should retain original batch"
    end

    # Verify destination vessel wasn't modified
    assert_nil @destination_vessel.reload.current_wine_batch

    # Verify source batches weren't modified
    [ @cab_batch, @merlot_batch ].each do |batch|
      batch.reload
      assert_equal "post_fermentation", batch.state
    end
  end
end
