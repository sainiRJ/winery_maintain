require "test_helper"

class VesselsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

    @vessel = vessels(:team_one_tank)

    wine_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "pre_fermentation",
      current_volume_liters: 600
    )
    @occupied_vessel = vessels(:team_one_french_barrel)
    @occupied_vessel.current_wine_batch = wine_batch
    @occupied_vessel.save!

    @valid_params = {
      vessel: {
        name: "New Tank",
        vessel_type: "fermentation_tank",
        capacity_liters: 1000,
        location: "Tank Room",
        can_ferment: true,
        can_age: false,
        can_blend: false,
        can_store: true,
        properties: { "tank_type" => "Stainless Steel" }
      }
    }
  end

  test "index allows team members to list vessels" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_vessels_url(@team), headers: auth_as(user)
      assert_response :success
    end
  end

  test "index denies access to non-members" do
    get team_vessels_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "index returns paginated list of vessels" do
    get team_vessels_url(@team),
      params: { per_page: 2 },
      headers: auth_as(@admin)
    assert_response :success

    vessels = response.parsed_body["items"]
    assert_equal 2, vessels.length
    assert_equal @team.vessels.count, response.parsed_body["pagination"]["total_count"]
  end

  test "show allows team members to view vessel" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_vessel_url(@team, @vessel), headers: auth_as(user)
      assert_response :success

      vessel = response.parsed_body
      assert_equal @vessel.name, vessel["name"]
      assert_equal @vessel.vessel_type, vessel["vessel_type"]
      assert_equal @vessel.capacity_liters.to_s, vessel["capacity_liters"]
      assert_equal @vessel.properties, vessel["properties"]
      assert_equal @vessel.can_ferment, vessel["can_ferment"]
      assert_equal @vessel.can_age, vessel["can_age"]
      assert_equal @vessel.can_blend, vessel["can_blend"]
      assert_equal @vessel.can_store, vessel["can_store"]
    end
  end

  test "show denies access to non-members" do
    get team_vessel_url(@team, @vessel), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "create allows admins and owners to create vessels" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        @valid_params[:vessel][:name] = "New tank"

        assert_difference("Vessel.count") do
          post team_vessels_url(@team),
            params: @valid_params,
            headers: auth_as(user)
          assert_response :created

          vessel = response.parsed_body
          assert_equal @valid_params[:vessel][:name], vessel["name"]
          assert_equal @valid_params[:vessel][:properties], vessel["properties"]
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  test "create denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference("Vessel.count") do
        post team_vessels_url(@team),
          params: @valid_params,
          headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end

  test "update allows admins and owners to modify vessels" do
    [ @admin, @owner ].each do |user|
      patch team_vessel_url(@team, @vessel),
        params: {
          vessel: {
            name: "Updated Name",
            properties: { tank_type: "Concrete" }
          }
        },
        headers: auth_as(user)
      assert_response :success

      @vessel.reload
      assert_equal "Updated Name", @vessel.name
      assert_equal "Concrete", @vessel.properties["tank_type"]
    end
  end

  test "update prevents changing vessel type" do
    patch team_vessel_url(@team, @vessel),
      params: {
        vessel: {
          vessel_type: "barrel",
          properties: { oak_type: "French" }
        }
      },
      headers: auth_as(@admin)
    assert_response :success

    @vessel.reload
    assert_equal "fermentation_tank", @vessel.vessel_type
    assert_nil @vessel.properties["oak_type"]
  end

  test "update denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      patch team_vessel_url(@team, @vessel),
        params: { vessel: { name: "Should Not Update" } },
        headers: auth_as(user)
      assert_response :forbidden

      assert_not_equal "Should Not Update", @vessel.reload.name
    end
  end

  test "destroy allows admins and owners to delete empty vessels" do
    [ @admin, @owner ].each do |user|
      # Create a vessel for each user to delete
      vessel = @team.vessels.create!(
        name: "To Delete #{user.id}",
        vessel_type: "fermentation_tank",
        capacity_liters: 1000
      )

      assert_difference("Vessel.count", -1) do
        delete team_vessel_url(@team, vessel), headers: auth_as(user)
        assert_response :no_content
      end
    end
  end

  test "destroy prevents deleting occupied vessels" do
    delete team_vessel_url(@team, @occupied_vessel), headers: auth_as(@admin)
    assert_response :unprocessable_entity
    assert_response_error "Cannot delete vessel while it's in use"
  end

  test "destroy denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference("Vessel.count") do
        delete team_vessel_url(@team, @vessel), headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end
end
