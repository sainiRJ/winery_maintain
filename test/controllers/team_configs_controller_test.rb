require "test_helper"

class TeamConfigsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @team = teams(:team_one)
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
  end

  test "show returns config" do
    get team_config_url(@team), headers: auth_as(@admin)
    assert_response :success
  end

  test "show denies access to non-admin" do
    get team_config_url(@team), headers: auth_as(@member)
    assert_response :forbidden
  end

  test "update allows admins to modify config" do
    custom_prompt = "Custom system prompt"

    patch team_config_url(@team),
      params: {
        team_config: {
          wine_batch_chat_system_prompt_override: custom_prompt
        }
      },
      headers: auth_as(@admin)

    assert_response :success
    assert_equal custom_prompt, @team.reload.config.wine_batch_chat_system_prompt
  end

  test "update denies access to non-admin" do
    patch team_config_url(@team),
      params: {
        team_config: {
          wine_batch_chat_system_prompt_override: "New prompt"
        }
      },
      headers: auth_as(@member)

    assert_response :forbidden
  end
end
