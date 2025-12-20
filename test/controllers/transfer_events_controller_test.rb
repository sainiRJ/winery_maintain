require "test_helper"

class TransferEventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

    # Create a wine batch with a source vessel
    @wine_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "fermentation",
      current_volume_liters: 1000
    )

    # Set up source vessel (currently holding wine)
    @source_vessel = vessels(:team_one_tank)
    @source_vessel.update!(current_wine_batch: @wine_batch)

    # Set up destination vessel (empty)
    @destination_vessel = vessels(:team_one_french_barrel)
    @destination_vessel.update!(current_wine_batch: nil)

    # Create a test transfer event
    service = TransferService.new
    result = service.create_transfer(
      TransferService::Input.new(
        user: @admin,
        wine_batch: @wine_batch,
        destination_vessels: [ @destination_vessel ],
        new_wine_batch_state: "aging",
        input_liters: 1000,
        output_liters: 995,
        notes: "Test transfer"
      )
    )
    @transfer_event = result.transfer_event

    @valid_params = {
      transfer_event: {
        wine_batch_id: @wine_batch.id,
        destination_vessel_ids: [ @destination_vessel.id ],
        new_wine_batch_state: "aging",
        input_liters: 1000,
        output_liters: 995,
        notes: "Moving to barrel"
      }
    }
  end

  test "index allows team members to list transfer events" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_transfer_events_url(@team), headers: auth_as(user)
      assert_response :success
    end
  end

  test "index denies access to non-members" do
    get team_transfer_events_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "index returns paginated list of transfer events" do
    get team_transfer_events_url(@team),
      params: { per_page: 2 },
      headers: auth_as(@admin)
    assert_response :success

    events = response.parsed_body["items"]
    assert_equal 1, events.length # We only created one event in setup
    assert_equal @team.transfer_events.count, response.parsed_body["pagination"]["total_count"]
  end

  test "show allows team members to view transfer event" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_transfer_event_url(@team, @transfer_event), headers: auth_as(user)
      assert_response :success

      event = response.parsed_body
      assert_equal @transfer_event.id, event["id"]
      assert_equal @transfer_event.new_wine_batch_state, event["new_wine_batch_state"]
      assert_equal @transfer_event.input_liters.to_s, event["input_liters"]
      assert_equal @transfer_event.output_liters.to_s, event["output_liters"]

      # Check that wine batch is included
      assert_not_nil event["wine_batch"]
      assert_equal @wine_batch.id, event["wine_batch"]["id"]

      # Check that vessels are included
      assert_not_empty event["source_vessels"]
      assert_not_empty event["destination_vessels"]
    end
  end

  test "show denies access to non-members" do
    get team_transfer_event_url(@team, @transfer_event), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "create allows admins and owners to create transfer events" do
    [ @admin, @owner ].each do |user|
      # Create a new batch for each test to avoid reusing the same vessels
      ActiveRecord::Base.transaction do
        batch = @team.wine_batches.create!(
          name: "New Batch #{user.id}",
          state: "fermentation",
          current_volume_liters: 1000
        )
        vessel = @team.vessels.create!(
          name: "New Tank #{user.id}",
          vessel_type: "fermentation_tank",
          capacity_liters: 1000
        )

        vessel.update!(current_wine_batch: batch)
        dest_vessel = @team.vessels.create!(
          name: "New Barrel #{user.id}",
          vessel_type: "oak_barrel",
          capacity_liters: 225,
          can_age: true
        )

        params = @valid_params.deep_dup
        params[:transfer_event][:wine_batch_id] = batch.id
        params[:transfer_event][:destination_vessel_ids] = [ dest_vessel.id ]

        assert_difference "TransferEvent.count" do
          post team_transfer_events_url(@team),
            params: params,
            headers: auth_as(user)
          assert_response :created
        end

        raise ActiveRecord::Rollback
      end
    end
  end

  test "create denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference "TransferEvent.count" do
        post team_transfer_events_url(@team),
          params: @valid_params,
          headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end

  test "destroy allows admins and owners to delete transfer events" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        # Create a new transfer for each user to delete
        batch = @team.wine_batches.create!(
          name: "Batch to Delete",
          state: "fermentation",
          current_volume_liters: 600
        )
        src_vessel = @team.vessels.create!(
          name: "Source Tank",
          vessel_type: "fermentation_tank",
          capacity_liters: 1000
        )
        dest_vessel = @team.vessels.create!(
          name: "Dest Barrel",
          vessel_type: "oak_barrel",
          capacity_liters: 225,
          can_age: true
        )

        src_vessel.update!(current_wine_batch: batch)
        result = TransferService.new.create_transfer(
          TransferService::Input.new(
            user: user,
            wine_batch: batch,
            destination_vessels: [ dest_vessel ],
            new_wine_batch_state: "aging",
            input_liters: 200,
            output_liters: 198,
            notes: "Transfer to delete"
          )
        )

        assert_difference "TransferEvent.count", -1 do
          delete team_transfer_event_url(@team, result.transfer_event),
            headers: auth_as(user)
          assert_response :no_content
        end

        raise ActiveRecord::Rollback
      end
    end
  end

  test "destroy denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference "TransferEvent.count" do
        delete team_transfer_event_url(@team, @transfer_event),
          headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end
end
