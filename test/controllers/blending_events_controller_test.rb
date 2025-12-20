require "test_helper"

class BlendingEventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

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

    # Set up source vessels
    @cab_vessel = vessels(:team_one_tank)
    @cab_vessel.update!(current_wine_batch: @cab_batch)

    @merlot_vessel = vessels(:team_one_tank).dup
    @merlot_vessel.name = "Tank A-2"
    @merlot_vessel.current_wine_batch = @merlot_batch
    @merlot_vessel.save!

    # Empty vessel for destination
    @destination_vessel = vessels(:team_one_french_barrel)
    @destination_vessel.update!(current_wine_batch: nil)

    # Create a test blending event
    service = BlendingService.new
    result = service.create_blend(
      BlendingService::Input.new(
        user: @admin,
        team: @team,
        name: "2024 Cab/Merlot Blend",
        source_batches: [ @cab_batch, @merlot_batch ],
        source_volumes: [ 600, 400 ],
        destination_vessels: [ @destination_vessel ],
        notes: "Test blend"
      )
    )
    @blending_event = result.blending_event

    @valid_params = {
      blending_event: {
        source_batch_ids: [ @cab_batch.id, @merlot_batch.id ],
        source_volumes: [ 600, 400 ],
        destination_vessel_ids: [ @destination_vessel.id ],
        name: "New Blend",
        notes: "Creating a blend"
      }
    }
  end

  test "index allows team members to list blending events" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_blending_events_url(@team), headers: auth_as(user)
      assert_response :success
    end
  end

  test "index denies access to non-members" do
    get team_blending_events_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "index returns paginated list of blending events" do
    get team_blending_events_url(@team),
      params: { per_page: 2 },
      headers: auth_as(@admin)
    assert_response :success

    events = response.parsed_body["items"]
    assert_equal 1, events.length # We only created one event in setup
    assert_equal @team.blending_events.count, response.parsed_body["pagination"]["total_count"]
  end

  test "show allows team members to view blending event" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_blending_event_url(@team, @blending_event), headers: auth_as(user)
      assert_response :success

      event = response.parsed_body
      assert_equal @blending_event.id, event["id"]
      assert_equal "1000.0", event["output_liters"]
      assert_equal "Test blend", event["notes"]

      # Check resulting wine batch info
      assert_not_nil event["wine_batch"]
      assert_equal "2024 Cab/Merlot Blend", event["wine_batch"]["name"]

      # Check source batch contributions
      sources = event["source_batches"]
      assert_equal 2, sources.length

      cab = sources.find { |s| s["wine_batch"]["name"] == "2024 Cab" }
      assert_equal "600.0", cab["source_volume_liters"]

      merlot = sources.find { |s| s["wine_batch"]["name"] == "2024 Merlot" }
      assert_equal "400.0", merlot["source_volume_liters"]
    end
  end

  test "show denies access to non-members" do
    get team_blending_event_url(@team, @blending_event), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "create allows admins and owners to create blending events" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        # Create new test batches and vessels for each user to avoid conflicts
        cab = @team.wine_batches.create!(
          name: "New Cab #{user.id}",
          state: "post_fermentation",
          current_volume_liters: 600
        )
        merlot = @team.wine_batches.create!(
          name: "New Merlot #{user.id}",
          state: "post_fermentation",
          current_volume_liters: 400
        )

        cab_vessel = @team.vessels.create!(
          name: "Tank #{user.id}-1",
          vessel_type: "fermentation_tank",
          capacity_liters: 1000
        )
        merlot_vessel = @team.vessels.create!(
          name: "Tank #{user.id}-2",
          vessel_type: "fermentation_tank",
          capacity_liters: 1000
        )
        dest_vessel = @team.vessels.create!(
          name: "Tank #{user.id}-3",
          vessel_type: "fermentation_tank",
          capacity_liters: 2000
        )

        cab_vessel.update!(current_wine_batch: cab)
        merlot_vessel.update!(current_wine_batch: merlot)

        params = {
          blending_event: {
            source_batch_ids: [ cab.id, merlot.id ],
            source_volumes: [ 600, 400 ],
            destination_vessel_ids: [ dest_vessel.id ],
            name: "Test Blend #{user.id}",
            notes: "Test blending"
          }
        }

        assert_difference [
          "BlendingEvent.count",
          "WineBatch.count"
        ], 1 do
          assert_difference "BlendingEventBatch.count", 2 do
            post team_blending_events_url(@team),
              params: params,
              headers: auth_as(user)
            assert_response :created

            event = response.parsed_body
            assert_equal "1000.0", event["output_liters"]
            assert_equal "Test blending", event["notes"]
          end
        end

        raise ActiveRecord::Rollback
      end
    end
  end

  test "create denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference [
        "BlendingEvent.count",
        "WineBatch.count",
        "BlendingEventBatch.count"
      ] do
        post team_blending_events_url(@team),
          params: @valid_params,
          headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end

  test "destroy allows admins and owners to delete blending events" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        # Create a new blend for each user to delete
        cab = @team.wine_batches.create!(
          name: "Cab to Delete #{user.id}",
          state: "post_fermentation",
          current_volume_liters: 600
        )
        merlot = @team.wine_batches.create!(
          name: "Merlot to Delete #{user.id}",
          state: "post_fermentation",
          current_volume_liters: 400
        )
        cab_vessel = @team.vessels.create!(
          name: "Tank #{user.id}-1",
          vessel_type: "fermentation_tank",
          capacity_liters: 1000
        )
        merlot_vessel = @team.vessels.create!(
          name: "Tank #{user.id}-2",
          vessel_type: "fermentation_tank",
          capacity_liters: 1000
        )
        dest_vessel = @team.vessels.create!(
          name: "Tank #{user.id}-3",
          vessel_type: "fermentation_tank",
          capacity_liters: 2000
        )
        cab_vessel.update!(current_wine_batch: cab)
        merlot_vessel.update!(current_wine_batch: merlot)

        result = BlendingService.new.create_blend(
          BlendingService::Input.new(
            user:,
            team: @team,
            name: "Test Blend #{user.id}",
            source_batches: [ cab, merlot ],
            source_volumes: [ 500, 500 ],
            destination_vessels: [ dest_vessel ],
            notes: "Blend to delete"
          )
        )

        assert_difference "BlendingEvent.count", -1 do
          assert_difference "BlendingEventBatch.count", -2 do
            assert_no_difference "WineBatch.count" do
              delete team_blending_event_url(@team, result.blending_event),
                headers: auth_as(user)
              assert_response :no_content
            end
          end
        end

        raise ActiveRecord::Rollback
      end
    end
  end

  test "destroy denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference [
        "BlendingEvent.count",
        "BlendingEventBatch.count"
      ] do
        delete team_blending_event_url(@team, @blending_event),
          headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end
end
