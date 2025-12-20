require "test_helper"

class WineProfilesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

    @wine_profile = wine_profiles(:team_one_cab_profile)

    @valid_params = {
      wine_profile: {
        name: "New Profile",
        description: "Bold red blend",
        target_alcohol_percentage: 14.5,
        target_ph: 3.7,
        target_total_acidity_g_per_l: 6.2,
        target_residual_sugar_g_per_l: 0.5,
        target_tannin_level: "high",
        target_body: "full",
        target_oak_influence: "heavy",
        target_aging_months: 24
      }
    }
  end

  test "index allows team members to list wine profiles" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_wine_profiles_url(@team), headers: auth_as(user)
      assert_response :success
    end
  end

  test "index denies access to non-members" do
    get team_wine_profiles_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "index returns paginated list of wine profiles" do
    get team_wine_profiles_url(@team),
      params: { per_page: 2 },
      headers: auth_as(@admin)
    assert_response :success

    profiles = response.parsed_body["items"]
    assert_equal 2, profiles.length
    assert_equal @team.wine_profiles.count, response.parsed_body["pagination"]["total_count"]
  end

  test "show allows team members to view wine profile" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_wine_profile_url(@team, @wine_profile), headers: auth_as(user)
      assert_response :success

      profile = response.parsed_body
      assert_equal @wine_profile.name, profile["name"]
      assert_equal @wine_profile.target_alcohol_percentage.to_s, profile["target_alcohol_percentage"]
      assert_equal @wine_profile.target_ph.to_s, profile["target_ph"]
      assert_equal @wine_profile.target_tannin_level, profile["target_tannin_level"]
      assert_equal @wine_profile.target_body, profile["target_body"]
    end
  end

  test "show denies access to non-members" do
    get team_wine_profile_url(@team, @wine_profile), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "create allows admins and owners to create wine profiles" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        assert_difference("WineProfile.count") do
          post team_wine_profiles_url(@team),
            params: @valid_params,
            headers: auth_as(user)
          assert_response :created

          profile = response.parsed_body
          assert_equal @valid_params[:wine_profile][:name], profile["name"]
          assert_equal @valid_params[:wine_profile][:target_alcohol_percentage].to_s, profile["target_alcohol_percentage"]
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  test "create denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference("WineProfile.count") do
        post team_wine_profiles_url(@team),
          params: @valid_params,
          headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end

  test "create validates parameters" do
    invalid_params = @valid_params.deep_dup
    invalid_params[:wine_profile][:target_alcohol_percentage] = 30 # Too high
    invalid_params[:wine_profile][:target_ph] = 1.0 # Too low
    invalid_params[:wine_profile][:target_tannin_level] = "super-high" # Invalid option

    assert_no_difference("WineProfile.count") do
      post team_wine_profiles_url(@team),
        params: invalid_params,
        headers: auth_as(@admin)
      assert_response :unprocessable_entity

      # Should have multiple validation errors
      errors = response.parsed_body["errors"]
      assert errors.any? { |e| e.match?(/alcohol percentage/i) }
      assert errors.any? { |e| e.match?(/ph/i) }
      assert errors.any? { |e| e.match?(/tannin level/i) }
    end
  end

  test "update allows admins and owners to modify wine profiles" do
    [ @admin, @owner ].each do |user|
      patch team_wine_profile_url(@team, @wine_profile),
        params: { wine_profile: { name: "Updated Profile" } },
        headers: auth_as(user)
      assert_response :success

      @wine_profile.reload
      assert_equal "Updated Profile", @wine_profile.name
    end
  end

  test "update denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      patch team_wine_profile_url(@team, @wine_profile),
        params: { wine_profile: { name: "Should Not Update" } },
        headers: auth_as(user)
      assert_response :forbidden

      assert_not_equal "Should Not Update", @wine_profile.reload.name
    end
  end

  test "update validates parameters" do
    patch team_wine_profile_url(@team, @wine_profile),
      params: { wine_profile: { target_alcohol_percentage: 30 } },
      headers: auth_as(@admin)
    assert_response :unprocessable_entity

    assert_not_equal 30, @wine_profile.reload.target_alcohol_percentage
  end

  test "destroy allows admins and owners to delete unused profiles" do
    [ @admin, @owner ].each do |user|
      new_profile = @team.wine_profiles.create!(
        name: "Profile to Delete",
        target_alcohol_percentage: 14.0,
        target_ph: 3.6
      )

      assert_difference("WineProfile.count", -1) do
        delete team_wine_profile_url(@team, new_profile),
          headers: auth_as(user)
        assert_response :no_content
      end
    end
  end

  test "destroy prevents deleting profiles in use" do
    # Create a wine batch using the profile
    @team.wine_batches.create!(
      name: "Using Profile",
      state: "aging",
      wine_profile: @wine_profile,
      current_volume_liters: 600
    )

    delete team_wine_profile_url(@team, @wine_profile),
      headers: auth_as(@admin)
    assert_response :unprocessable_entity
    assert_response_error "Cannot delete profile while it's in use"
  end

  test "destroy denies access to regular members and viewers" do
    [ @member, @viewer, @non_member ].each do |user|
      assert_no_difference("WineProfile.count") do
        delete team_wine_profile_url(@team, @wine_profile),
          headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end
end
