require "test_helper"

class WineBatchesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

    # Create some test wine batches
    @wine_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "pre_fermentation",
      current_volume_liters: 600
    )

    # Create vineyard block and intake event for testing show with intake details
    @vineyard_block = @team.vineyard_blocks.create!(
      name: "New Block"
    )

    @intake_event = IntakeEvent.create!(
      user: @admin,
      vineyard_block: @vineyard_block,
      wine_batch: @wine_batch,
      vintage_year: 2024,
      quantity_kg: 1000,
      quantity_liters: 750,
      intake_at: 1.day.ago
    )
  end

  test "index allows team members to list wine batches" do
    [ @admin, @member, @owner ].each do |user|
      get team_wine_batches_url(@team), headers: auth_as(user)
      assert_response :success
    end
  end

  test "index denies access to non-members" do
    get team_wine_batches_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "show allows team members to view wine batch with intake details" do
    [ @admin, @member, @owner ].each do |user|
      get team_wine_batch_url(@team, @wine_batch), headers: auth_as(user)
      assert_response :success

      # Verify intake event details are included
      batch = response.parsed_body
      assert_equal @wine_batch.name, batch["name"]
      assert_not_nil batch["intake_event"]
      assert_equal @vineyard_block.id, batch["intake_event"]["vineyard_block_id"]
    end
  end

  test "show denies access to non-members" do
    get team_wine_batch_url(@team, @wine_batch), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "destroy allows admins and owners to delete wine batches" do
    [ @admin, @owner ].each do |user|
      batch = @team.wine_batches.create!(
        name: "Batch to Delete",
        state: "pre_fermentation",
        current_volume_liters: 600
      )

      assert_difference("WineBatch.count", -1) do
        delete team_wine_batch_url(@team, batch), headers: auth_as(user)
        assert_response :no_content
      end
    end
  end

  test "destroy denies access to regular members and non-members" do
    [ @member, @non_member ].each do |user|
      assert_no_difference("WineBatch.count") do
        delete team_wine_batch_url(@team, @wine_batch), headers: auth_as(user)
        assert_response :forbidden
      end
    end
  end

  test "update allows assigning wine profile" do
    # Use profiles from fixtures
    profile = wine_profiles(:team_one_cab_profile)

    patch team_wine_batch_url(@team, @wine_batch),
      params: { wine_batch: { wine_profile_id: profile.id } },
      headers: auth_as(@admin)

    assert_response :success
    assert_equal profile.id, @wine_batch.reload.wine_profile_id
  end

  test "update prevents assigning profile from different team" do
    other_profile = wine_profiles(:team_two_sauv_blanc_profile)

    patch team_wine_batch_url(@team, @wine_batch),
      params: { wine_batch: { wine_profile_id: other_profile.id } },
      headers: auth_as(@admin)

    assert_response :unprocessable_entity
    assert_nil @wine_batch.reload.wine_profile_id
  end

  test "update allows clearing wine profile" do
    # First assign a profile
    @wine_batch.update!(wine_profile: wine_profiles(:team_one_cab_profile))

    patch team_wine_batch_url(@team, @wine_batch),
      params: { wine_batch: { wine_profile_id: nil } },
      headers: auth_as(@admin)

    assert_response :success
    assert_nil @wine_batch.reload.wine_profile_id
  end

  test "index filters by wine profile" do
    profile = wine_profiles(:team_one_cab_profile)

    # Create some test batches with and without the profile
    batch1 = @team.wine_batches.create!(
      name: "With Profile",
      state: "aging",
      wine_profile: profile,
      current_volume_liters: 600
    )
    @team.wine_batches.create!(
      name: "Without Profile",
      state: "aging",
      current_volume_liters: 600
    )

    get team_wine_profile_wine_batches_url(@team, profile),
      headers: auth_as(@member)
    assert_response :success

    batches = response.parsed_body["items"]
    assert_equal 1, batches.length
    assert_equal batch1.id, batches.first["id"]
  end
end
