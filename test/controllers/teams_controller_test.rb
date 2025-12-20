require "test_helper"

class TeamsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:team_one_owner)
    @team = teams(:team_one)
    @other_user = users(:team_two_owner)
    @other_team = teams(:team_two)
  end

  test "index returns user's teams" do
    get teams_url, headers: auth_as(@user)
    assert_response :success

    teams = response.parsed_body["items"]
    assert_equal @user.teams.count, teams.length
    assert_equal @team.id, teams.first["id"]
  end

  test "show returns team with members" do
    get team_url(@team), headers: auth_as(@user)
    assert_response :success

    team = response.parsed_body
    assert_equal @team.name, team["name"]
    assert team["members"].any? { |m| m["user"]["id"] == @user.id }
  end

  test "show returns forbidden for non-member" do
    get team_url(@other_team), headers: auth_as(@user)
    assert_response :not_found
  end

  test "create creates a new team" do
    assert_difference -> { Team.count } => 1, -> { TeamMembership.count } => 1 do
      post teams_url,
        params: { team: { name: "New Team" } },
        headers: auth_as(@user)
    end

    assert_response :created
    team = response.parsed_body
    assert_equal "New Team", team["name"]
    assert team["members"].any? { |m| m["user"]["id"] == @user.id && m["role"] == "owner" }
  end

  test "update changes team name" do
    patch team_url(@team),
      params: { team: { name: "Updated Name" } },
      headers: auth_as(@user)

    assert_response :success
    assert_equal "Updated Name", response.parsed_body["name"]
    assert_equal "Updated Name", @team.reload.name
  end

  test "update returns forbidden for non-owner" do
    # Make @user a regular member of @other_team
    @other_team.team_memberships.create!(user: @user, role: :member)

    patch team_url(@other_team),
      params: { team: { name: "Updated Name" } },
      headers: auth_as(@user)

    assert_response :forbidden
  end

  test "destroy removes team" do
    assert_difference -> { Team.count } => -1 do
      delete team_url(@team), headers: auth_as(@user)
    end

    assert_response :no_content
  end

  test "destroy returns forbidden for non-owner" do
    # Make @user a regular member of @other_team
    @other_team.team_memberships.create!(user: @user, role: :member)

    assert_no_difference -> { Team.count } do
      delete team_url(@other_team), headers: auth_as(@user)
    end

    assert_response :forbidden
  end
end
