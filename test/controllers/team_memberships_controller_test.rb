require "test_helper"

class TeamMembershipsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:team_one_owner)
    @team = teams(:team_one)
    @other_user = users(:team_two_owner)
    @other_team = teams(:team_two)

    # Ensure @user is owner of @team
    @membership = @team.team_memberships.owners.first
    assert_equal @user, @membership.user
  end

  test "create adds a new member" do
    assert_difference -> { @team.team_memberships.count } => 1 do
      post team_memberships_url(@team),
        params: { membership: { user_id: @other_user.id, role: "member" } },
        headers: auth_as(@user)
    end

    assert_response :success
    membership = @team.team_memberships.find_by(user: @other_user)
    assert_equal "member", membership.role
  end

  test "create returns forbidden for non-owner" do
    # Make @user a regular member of @other_team
    @other_team.team_memberships.create!(user: @user, role: :member)

    assert_no_difference -> { @other_team.team_memberships.count } do
      post team_memberships_url(@other_team),
        params: { membership: { user_id: @other_user.id, role: "member" } },
        headers: auth_as(@user)
    end

    assert_response :forbidden
  end

  test "update changes member role" do
    membership = @team.team_memberships.create!(user: @other_user, role: :member)

    patch team_membership_url(@team, membership),
      params: { membership: { role: "admin" } },
      headers: auth_as(@user)

    assert_response :success
    assert_equal "admin", membership.reload.role
  end

  test "update returns forbidden for non-owner" do
    team = Team.create!(name: "Test Team")
    non_owner_membership = team.team_memberships.create!(user: @user, role: :member)

    # user tries to update their own membership to admin, being a member
    patch team_membership_url(team, non_owner_membership),
      params: { membership: { role: "admin" } },
      headers: auth_as(@user)

    assert_response :forbidden
    assert_equal "member", non_owner_membership.reload.role
  end

  test "cannot demote last owner" do
    patch team_membership_url(@team, @membership),
      params: { membership: { role: "member" } },
      headers: auth_as(@user)

    assert_response :unprocessable_entity
    assert_equal "owner", @membership.reload.role
  end

  test "destroy removes a member" do
    membership = @team.team_memberships.create!(user: @other_user, role: :member)

    assert_difference -> { @team.team_memberships.count } => -1 do
      delete team_membership_url(@team, membership), headers: auth_as(@user)
    end

    assert_response :success
  end

  test "destroy returns forbidden for non-owner" do
    team = Team.create!(name: "Test Team")
    non_owner_membership = team.team_memberships.create!(user: @user, role: :member)

    assert_no_difference -> { team.team_memberships.count } do
      delete team_membership_url(team, non_owner_membership),
        headers: auth_as(@user)
    end

    assert_response :forbidden
  end

  test "cannot remove last owner" do
    assert_no_difference -> { @team.team_memberships.count } do
      delete team_membership_url(@team, @membership), headers: auth_as(@user)
      assert_response :unprocessable_entity
    end
  end

  private

  def team_memberships_url(team)
    team_memberships_path(team)
  end

  def team_membership_url(team, membership)
    team_membership_path(team, membership)
  end
end
