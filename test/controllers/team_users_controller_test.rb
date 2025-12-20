require "test_helper"

class TeamUsersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)
  end

  test "index allows team members to list users" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_users_url(@team), headers: auth_as(user)
      assert_response :success

      members = response.parsed_body["items"]
      assert_equal @team.users.count, members.length

      # Verify roles are included
      member_entry = members.find { |m| m["user"]["id"] == @owner.id }
      assert_equal "owner", member_entry["role"]
    end
  end

  test "index denies access to non-members" do
    get team_users_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "show returns user details with role" do
    get team_user_url(@team, @admin), headers: auth_as(@member)
    assert_response :success

    member = response.parsed_body
    assert_equal @admin.id, member["user"]["id"]
    assert_equal @admin.name, member["user"]["name"]
    assert_equal @admin.email, member["user"]["email"]
    assert_equal "admin", member["role"]
  end

  test "show denies access to non-members" do
    get team_user_url(@team, @admin), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "intake_events lists user's team intake events" do
    get team_user_intake_events_url(@team, @admin), headers: auth_as(@member)
    assert_response :success

    events = response.parsed_body["items"]
    assert events.all? { |e| e["user"]["id"] == @admin.id }
  end

  private

  def team_users_url(team)
    team_users_path(team)
  end

  def team_user_url(team, user)
    team_user_path(team, user)
  end

  def team_user_intake_events_url(team, user)
    team_user_intake_events_path(team, user)
  end
end
