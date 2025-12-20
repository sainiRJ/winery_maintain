require "test_helper"

class VineyardBlocksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

    @vineyard_block = @team.vineyard_blocks.create!(
      name: "Test Block",
      variety: "Cabernet Sauvignon",
      grower: "John Smith",
      vine_spacing: "6x8",
      trellis_system: "VSP",
      sub_ava: "Rutherford",
      micro_ava: "Rutherford Bench",
      soil_type: "Sandy Loam",
      average_vigor: "Medium"
    )

    @create_params = {
      vineyard_block: {
        name: "New Block",
        variety: "Merlot",
        grower: "Jane Doe",
        vine_spacing: "6x4"
      }
    }

    @update_params = {
      vineyard_block: {
        variety: "Petit Verdot",
        additional_notes: "Updated notes"
      }
    }
  end

  test "index allows team members to list vineyard blocks" do
    [ @admin, @member, @owner ].each do |user|
      get team_vineyard_blocks_url(@team), headers: auth_as(user)
      assert_response :success
    end
  end

  test "index denies access to non-members" do
    get team_vineyard_blocks_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "show allows team members to view vineyard block" do
    [ @admin, @member, @owner ].each do |user|
      get team_vineyard_block_url(@team, @vineyard_block), headers: auth_as(user)
      assert_response :success
    end
  end

  test "show denies access to non-members" do
    get team_vineyard_block_url(@team, @vineyard_block), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "create allows admins and owners to create vineyard blocks" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        @create_params[:vineyard_block][:name] = "New Block"
        assert_difference("VineyardBlock.count") do
          post team_vineyard_blocks_url(@team),
            params: @create_params,
            headers: auth_as(user)
          assert_response :created
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  test "create denies access to regular members and non-members" do
    [ @member, @non_member ].each do |user|
      assert_no_difference("VineyardBlock.count") do
        post team_vineyard_blocks_url(@team),
          params: @create_params,
          headers: auth_as(user)
      end
      assert_response :forbidden
    end
  end

  test "update allows admins and owners to modify vineyard blocks" do
    [ @admin, @owner ].each do |user|
      patch team_vineyard_block_url(@team, @vineyard_block),
        params: @update_params,
        headers: auth_as(user)
      assert_response :success
      @vineyard_block.reload
      assert_equal "Petit Verdot", @vineyard_block.variety
    end
  end

  test "update denies access to regular members and non-members" do
    [ @member, @non_member ].each do |user|
      patch team_vineyard_block_url(@team, @vineyard_block),
        params: @update_params,
        headers: auth_as(user)
      assert_response :forbidden
    end
  end

  test "destroy allows admins and owners to delete vineyard blocks" do
    [ @admin, @owner ].each do |user|
      ActiveRecord::Base.transaction do
        block = @team.vineyard_blocks.create!(name: "Block to Delete")
        assert_difference("VineyardBlock.count", -1) do
          delete team_vineyard_block_url(@team, block),
            headers: auth_as(user)
        end
        assert_response :no_content
        raise ActiveRecord::Rollback
      end
    end
  end

  test "destroy denies access to regular members and non-members" do
    [ @member, @non_member ].each do |user|
      assert_no_difference("VineyardBlock.count") do
        delete team_vineyard_block_url(@team, @vineyard_block),
          headers: auth_as(user)
      end
      assert_response :forbidden
    end
  end
end
