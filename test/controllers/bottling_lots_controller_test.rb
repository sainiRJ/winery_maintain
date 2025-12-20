require "test_helper"

class BottlingLotsControllerTest < ActionDispatch::IntegrationTest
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

    # Create a test bottling lot through the bottling service
    service = BottlingService.new
    result = service.create_bottling(
      BottlingService::Input.new(
        user: @admin,
        wine_batch: @wine_batch,
        bottle_capacity_ml: 750,
        bottle_count: 300,
        name: "Test Lot",
        wine_profile: @profile
      )
    )
    @bottling_lot = result.bottling_lot
  end

  test "index allows team members to list bottling lots" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_bottling_lots_url(@team), headers: auth_as(user)
      assert_response :success
    end
  end

  test "index denies access to non-members" do
    get team_bottling_lots_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "index returns paginated list of bottling lots" do
    # Create a few more lots for pagination testing
    2.times do |i|
      batch = @team.wine_batches.create!(
        name: "Batch #{i}",
        state: "post_fermentation",
        current_volume_liters: 600
      )
      service = BottlingService.new
      service.create_bottling(
        BottlingService::Input.new(
          user: @admin,
          wine_batch: batch,
          bottle_capacity_ml: 750,
          bottle_count: 300,
          name: "Lot #{i}",
          wine_profile: @profile
        )
      )
    end

    get team_bottling_lots_url(@team),
      params: { per_page: 2 },
      headers: auth_as(@admin)
    assert_response :success

    lots = response.parsed_body["items"]
    assert_equal 2, lots.length
    assert_equal @team.bottling_lots.count, response.parsed_body["pagination"]["total_count"]
  end

  test "show allows team members to view bottling lot" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_bottling_lot_url(@team, @bottling_lot), headers: auth_as(user)
      assert_response :success

      lot = response.parsed_body
      assert_equal @bottling_lot.name, lot["name"]
      assert_equal @bottling_lot.bottle_capacity_ml, lot["bottle_capacity_ml"]
      assert_equal @bottling_lot.bottle_count, lot["bottle_count"]

      # Check that associated bottling event is included
      assert_not_nil lot["bottling_event"]
      assert_equal @wine_batch.id, lot["bottling_event"]["wine_batch_id"]
      assert_equal @bottling_lot.id, lot["bottling_event"]["bottling_lot_id"]
    end
  end

  test "show denies access to non-members" do
    get team_bottling_lot_url(@team, @bottling_lot), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "update allows admins and owners to modify bottling lots" do
    [ @admin, @owner ].each do |user|
      patch team_bottling_lot_url(@team, @bottling_lot),
        params: { bottling_lot: { name: "Updated Lot Name" } },
        headers: auth_as(user)

      assert_response :success
      assert_equal "Updated Lot Name", @bottling_lot.reload.name
    end
  end

  test "update denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      patch team_bottling_lot_url(@team, @bottling_lot),
        params: { bottling_lot: { name: "Should Not Update" } },
        headers: auth_as(user)

      assert_response :forbidden
      assert_not_equal "Should Not Update", @bottling_lot.reload.name
    end
  end

  test "update validates input" do
    patch team_bottling_lot_url(@team, @bottling_lot),
      params: { bottling_lot: { bottle_count: -1 } },
      headers: auth_as(@admin)

    assert_response :unprocessable_entity
    assert_equal 300, @bottling_lot.reload.bottle_count
  end

  test "destroy allows admins and owners to delete bottling lots" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        # Create a new lot for each user to delete
        batch = @team.wine_batches.create!(
          name: "Batch to Delete",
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
            name: "Lot to Delete"
          )
        )
        lot = result.bottling_lot

        assert_difference "BottlingLot.count", -1 do
          assert_difference "BottlingEvent.count", -1 do
            assert_no_difference "WineBatch.count" do
              delete team_bottling_lot_url(@team, lot), headers: auth_as(user)
              assert_response :no_content
            end
          end
        end

        assert WineBatch.exists?(batch.id)
        raise ActiveRecord::Rollback
      end
    end
  end

  test "destroy denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference "BottlingLot.count" do
        delete team_bottling_lot_url(@team, @bottling_lot), headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end

  test "index filters by wine profile" do
    other_profile = wine_profiles(:team_one_chard_profile)

    # Create another bottling lot with a different profile
    other_batch = @team.wine_batches.create!(
      name: "Other Batch",
      state: "post_fermentation",
      current_volume_liters: 600
    )
    service = BottlingService.new
    service.create_bottling(
      BottlingService::Input.new(
        user: @admin,
        wine_batch: other_batch,
        bottle_capacity_ml: 750,
        bottle_count: 300,
        name: "Other Lot",
        wine_profile: other_profile
      )
    )

    get team_wine_profile_bottling_lots_url(@team, @profile),
      headers: auth_as(@member)
    assert_response :success

    lots = response.parsed_body["items"]
    assert_equal 1, lots.length
    assert_equal @bottling_lot.id, lots.first["id"]
  end
end
