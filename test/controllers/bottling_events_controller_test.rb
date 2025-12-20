require "test_helper"

class BottlingEventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

    # Create a test wine batch
    @wine_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "post_fermentation",
      current_volume_liters: 600
    )

    @profile = wine_profiles(:team_one_cab_profile)

    # Create a test bottling lot and event through the bottling service
    service = BottlingService.new
    result = service.create_bottling(
      BottlingService::Input.new(
        user: @admin,
        wine_batch: @wine_batch,
        bottle_capacity_ml: 750,
        bottle_count: 300,
        name: "Test Bottling",
        wine_profile: @profile
      )
    )
    @bottling_lot = result.bottling_lot
    @bottling_event = result.bottling_event
  end

  test "index allows team members to list bottling events" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_bottling_events_url(@team), headers: auth_as(user)
      assert_response :success
    end
  end

  test "index denies access to non-members" do
    get team_bottling_events_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "index returns paginated list of bottling events" do
    # Create a few more events for pagination testing
    2.times do |i|
      batch = @team.wine_batches.create!(
        name: "Batch #{i}",
        state: "post_fermentation",
        wine_profile: @profile,
        current_volume_liters: 600
      )
      service = BottlingService.new
      service.create_bottling(
        BottlingService::Input.new(
          user: @admin,
          wine_batch: batch,
          bottle_capacity_ml: 750,
          bottle_count: 300,
          name: "Lot #{i}"
        )
      )
    end

    get team_bottling_events_url(@team),
      params: { per_page: 2 },
      headers: auth_as(@admin)
    assert_response :success

    events = response.parsed_body["items"]
    assert_equal 2, events.length
    assert_equal @team.bottling_events.count, response.parsed_body["pagination"]["total_count"]
  end

  test "show allows team members to view bottling event" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_bottling_event_url(@team, @bottling_event), headers: auth_as(user)
      assert_response :success

      event = response.parsed_body
      assert_equal @bottling_event.id, event["id"]
      assert_equal @bottling_event.bottled_at.as_json, event["bottled_at"]

      # Check associated wine batch and bottling lot are included
      assert_not_nil event["wine_batch"]
      assert_equal @wine_batch.id, event["wine_batch"]["id"]
      assert_not_nil event["bottling_lot"]
      assert_equal @bottling_lot.id, event["bottling_lot"]["id"]
    end
  end

  test "show denies access to non-members" do
    get team_bottling_event_url(@team, @bottling_event), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "create allows admins and owners to create bottling events" do
    [ @admin, @owner ].each do |user|
      # Create a new batch for each user to bottle
      batch = @team.wine_batches.create!(
        name: "New Batch #{user.id}",
        state: "post_fermentation",
        wine_profile: @profile,
        current_volume_liters: 600
      )

      assert_difference [ "BottlingEvent.count", "BottlingLot.count" ] do
        post team_bottling_events_url(@team),
          params: {
            bottling_event: {
              wine_batch_id: batch.id,
              wine_profile_id: @profile.id,
              bottle_capacity_ml: 750,
              bottle_count: 300,
              name: "New Bottling #{user.id}"
            }
          },
          headers: auth_as(user)
        assert_response :created
      end

      # Verify the batch was successfully bottled
      event = BottlingEvent.last
      assert_equal batch, event.wine_batch
      assert_equal 750, event.bottling_lot.bottle_capacity_ml
      assert_equal 300, event.bottling_lot.bottle_count
    end
  end

  test "create denies access to regular members and viewers" do
    batch = @team.wine_batches.create!(
      name: "Test Batch",
      state: "post_fermentation",
      current_volume_liters: 600
    )

    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference [ "BottlingEvent.count", "BottlingLot.count" ] do
        post team_bottling_events_url(@team),
          params: {
            bottling_event: {
              wine_batch_id: batch.id,
              bottle_capacity_ml: 750,
              bottle_count: 300,
              name: "Should Not Create"
            }
          },
          headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end

  test "create validates wine batch belongs to team" do
    other_team = teams(:team_two)
    other_batch = other_team.wine_batches.create!(
      name: "Other Team Batch",
      state: "post_fermentation",
      current_volume_liters: 600
    )

    assert_no_difference [ "BottlingEvent.count", "BottlingLot.count" ] do
      post team_bottling_events_url(@team),
        params: {
          bottling_event: {
            wine_batch_id: other_batch.id,
            bottle_capacity_ml: 750,
            bottle_count: 300,
            name: "Should Not Create"
          }
        },
        headers: auth_as(@admin)
      assert_response :not_found
    end
  end

  test "create prevents bottling same batch twice" do
    # Switch to a non-terminal state to allow bottling again
    assert_equal "bottled", @wine_batch.state
    @wine_batch.update!(state: :post_fermentation)

    # Then try bottling one more time.
    assert_no_difference [ "BottlingEvent.count", "BottlingLot.count" ] do
      post team_bottling_events_url(@team),
        params: {
          bottling_event: {
            wine_batch_id: @wine_batch.id,
            wine_profile_id: @profile.id,
            bottle_capacity_ml: 750,
            bottle_count: 300,
            name: "Should Not Create"
          }
        },
        headers: auth_as(@admin)
      assert_response :unprocessable_entity
    end
  end

  test "update allows admins and owners to modify bottling event" do
    new_time = Time.current

    [ @admin, @owner ].each do |user|
      patch team_bottling_event_url(@team, @bottling_event),
        params: {
          bottling_event: {
            bottled_at: new_time
          }
        },
        headers: auth_as(user)
      assert_response :success

      @bottling_event.reload
      assert_equal new_time.to_i, @bottling_event.bottled_at.to_i
    end
  end

  test "update denies access to regular members and viewers" do
    original_time = @bottling_event.bottled_at
    new_time = Time.current

    [ @member, @viewer, @non_member ].each do |user|
      patch team_bottling_event_url(@team, @bottling_event),
        params: {
          bottling_event: {
            bottled_at: new_time
          }
        },
        headers: auth_as(user)
      assert_response :forbidden

      @bottling_event.reload
      assert_equal original_time.to_i, @bottling_event.bottled_at.to_i
    end
  end

  test "destroy allows admins and owners to delete bottling events" do
    [ @admin, @owner ].each do |user|
      # Create a new batch and bottling for each user to delete
      batch = @team.wine_batches.create!(
        name: "Batch to Delete #{user.id}",
        state: "post_fermentation",
        wine_profile: @profile,
        current_volume_liters: 600
      )
      result = BottlingService.new.create_bottling(
        BottlingService::Input.new(
          user:,
          wine_batch: batch,
          bottle_capacity_ml: 750,
          bottle_count: 300,
          name: "Lot to Delete #{user.id}"
        )
      )
      event = result.bottling_event

      # Deleting a bottling event also deletes the resulting bottling lot,
      # but not the originating wine batch.
      assert_difference [ "BottlingEvent.count", "BottlingLot.count" ], -1 do
        assert_no_difference "WineBatch.count" do
          delete team_bottling_event_url(@team, event), headers: auth_as(user)
          assert_response :no_content
        end
      end

      assert WineBatch.exists?(batch.id)
    end
  end

  test "destroy denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference [ "BottlingEvent.count", "BottlingLot.count" ] do
        delete team_bottling_event_url(@team, @bottling_event), headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end
end
