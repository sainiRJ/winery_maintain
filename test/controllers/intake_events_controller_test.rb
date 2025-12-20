require "test_helper"

class IntakeEventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

    @vineyard_block = @team.vineyard_blocks.create!(
      name: "New Block",
      variety: "Cabernet Sauvignon"
    )

    @wine_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "pre_fermentation",
      current_volume_liters: 600
    )

    @unoccupied_vessel = vessels(:team_one_tank)
    @occupied_vessel = vessels(:team_one_tank).dup
    @occupied_vessel.name = "Tank A-2"
    @occupied_vessel.current_wine_batch = @wine_batch
    @occupied_vessel.save!

    @intake_event = IntakeEvent.create!(
      user: @admin,
      vineyard_block: @vineyard_block,
      wine_batch: @wine_batch,
      vintage_year: 2024,
      quantity_kg: 1000,
      quantity_liters: 750,
      vessels: [ @occupied_vessel ],
      intake_at: 1.day.ago
    )

    @valid_params = {
      intake_event: {
        vineyard_block_id: @vineyard_block.id,
        vintage_year: 2024,
        quantity_kg: 2000,
        quantity_liters: 1500,
        name: "Special Reserve",
        vessel_ids: [ @unoccupied_vessel.id ]
      }
    }
  end

  test "index lists all team intake events" do
    get team_intake_events_url(@team), headers: auth_as(@admin)
    assert_response :success
  end

  test "index filters by vineyard block" do
    get team_vineyard_block_intake_events_url(@team, @vineyard_block),
      headers: auth_as(@admin)
    assert_response :success

    events = response.parsed_body["items"]
    assert_equal 1, events.length
    assert_equal @vineyard_block.id, events.first["vineyard_block"]["id"]
  end

  test "show returns intake event details" do
    get team_intake_event_url(@team, @intake_event), headers: auth_as(@admin)
    assert_response :success

    event = response.parsed_body
    assert_equal @vineyard_block.id, event["vineyard_block"]["id"]
    assert_equal @wine_batch.id, event["wine_batch"]["id"]
  end

  test "show can access through wine batch" do
    get team_wine_batch_intake_event_url(@team, @wine_batch), headers: auth_as(@admin)
    assert_response :success

    event = response.parsed_body
    assert_equal @wine_batch.id, event["wine_batch"]["id"]
  end

  test "create allows admins to create new intake events" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        assert_difference([ "WineBatch.count", "IntakeEvent.count" ]) do
          post team_intake_events_url(@team),
            params: @valid_params,
            headers: auth_as(user)
          assert_response :created
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  test "create denies access to regular members" do
    assert_no_difference([ "WineBatch.count", "IntakeEvent.count" ]) do
      post team_intake_events_url(@team),
        params: @valid_params,
        headers: auth_as(@member)
    end
    assert_response :forbidden
  end

  test "create validates input" do
    @valid_params[:intake_event][:quantity_kg] = -1

    assert_no_difference([ "WineBatch.count", "IntakeEvent.count" ]) do
      post team_intake_events_url(@team),
        params: @valid_params,
        headers: auth_as(@admin)
    end
    assert_response :unprocessable_entity
  end

  test "update allows admins to modify intake events" do
    [ @admin, @owner ].each do |user|
      patch team_intake_event_url(@team, @intake_event),
        params: { intake_event: { quantity_kg: 1500 } },
        headers: auth_as(user)

      assert_response :success
      assert_equal 1500, @intake_event.reload.quantity_kg
    end
  end

  test "update denies access to regular members" do
    patch team_intake_event_url(@team, @intake_event),
      params: { intake_event: { quantity_kg: 1500 } },
      headers: auth_as(@member)

    assert_response :forbidden
    assert_equal 1000, @intake_event.reload.quantity_kg
  end

  test "update validates input" do
    patch team_intake_event_url(@team, @intake_event),
      params: { intake_event: { quantity_kg: -1 } },
      headers: auth_as(@admin)

    assert_response :unprocessable_entity
    assert_equal 1000, @intake_event.reload.quantity_kg
  end

  test "delete removes both intake event and associated wine batch" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        assert_difference([ "IntakeEvent.count", "WineBatch.count" ], -1) do
          delete team_intake_event_url(@team, @intake_event),
            headers: auth_as(user)
          assert_response :success
        end

        # Verify wine batch was destroyed
        assert_raises(ActiveRecord::RecordNotFound) do
          @wine_batch.reload
        end

        # Verify intake event was destroyed
        assert_raises(ActiveRecord::RecordNotFound) do
          @intake_event.reload
        end

        # Verify IntakeEventVessel was destroyed
        assert_raises(ActiveRecord::RecordNotFound) do
          IntakeEventVessel.find_by!(
            intake_event: @intake_event,
            vessel: @occupied_vessel
          )
        end

        # Verify occupied vessels are no longer linked to a wine batch
        assert_nil @occupied_vessel.reload.current_wine_batch

        raise ActiveRecord::Rollback
      end
    end
  end

  test "delete denies access to regular members" do
    assert_no_difference([ "IntakeEvent.count", "WineBatch.count" ]) do
      delete team_intake_event_url(@team, @intake_event),
        headers: auth_as(@member)
      assert_response :forbidden
    end

    assert_nothing_raised do
      @wine_batch.reload
    end
  end
end
