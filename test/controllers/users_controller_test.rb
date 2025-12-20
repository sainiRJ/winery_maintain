require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:team_one_owner)
  end

  test "show returns user details" do
    get user_url, headers: auth_as(@user)

    assert_response :success
    assert_equal @user.email, response.parsed_body["email"]
    assert_equal @user.name, response.parsed_body["name"]
  end

  test "show without token returns unauthorized" do
    get user_url
    assert_response :unauthorized
  end

  test "update with valid params updates the user" do
    patch user_url,
      params: { user: { name: "New Name" } },
      headers: auth_as(@user)

    assert_response :success
    assert_equal "New Name", response.parsed_body["name"]
    assert_equal "New Name", @user.reload.name
  end
end
