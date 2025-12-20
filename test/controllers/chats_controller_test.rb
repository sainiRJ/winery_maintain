require "test_helper"

class ChatsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_owner)
    @other_team = teams(:team_two)
    @other_user = users(:team_two_owner)
    @chat = chats(:user_one_chat)
    @other_chat = chats(:user_two_chat)
  end

  test "index without token returns unauthorized" do
    get team_chats_url(@team)
    assert_response :unauthorized
  end

  test "index returns user's chats" do
    get team_chats_url(@team), headers: auth_as(@user)
    assert_response :success

    chats = response.parsed_body["items"]
    assert_equal 2, chats.length
    assert_equal @chat.id, chats.first["id"]
  end

  test "index returns empty array when user has no chats" do
    user = User.create!(email: "nochat@example.com", name: "No Chat")

    get team_chats_url(@team), headers: auth_as(user)
    assert_response :success

    assert_equal [], response.parsed_body["items"]
  end

  test "show without token returns unauthorized" do
    get team_chat_url(@team, @chat)
    assert_response :unauthorized
  end

  test "show returns chat with messages" do
    # Create and associate a wine batch with the chat
    wine_batch = WineBatch.create!(
      name: "Test Wine Batch",
      team: @team,
      state: "fermentation",
      current_volume_liters: 100
    )
    @chat.update!(wine_batch: wine_batch)

    assert @chat.messages.length > 0

    get team_chat_url(@team, @chat), headers: auth_as(@user)
    assert_response :success

    chat = response.parsed_body
    assert_equal @chat.id, chat["id"]
    assert_equal @chat.title, chat["title"]
    assert_nil chat["system_prompt"] # system prompt is internal

    messages = chat["messages"]
    assert_equal @chat.messages.length, messages.length
  end

  test "show returns not found for nonexistent chat" do
    get team_chat_url(@team, id: 12345), headers: auth_as(@user)
    assert_response :not_found
  end

  test "show returns not found for other user's chat" do
    get team_chat_url(@other_team, @other_chat), headers: auth_as(@user)
    assert_response :not_found
  end

  test "destroy without token returns unauthorized" do
    delete team_chat_url(@team, @chat)
    assert_response :unauthorized
  end

  test "destroy removes chat" do
    assert_difference("Chat.count", -1) do
      delete team_chat_url(@team, @chat), headers: auth_as(@user)
    end

    assert_response :no_content
    assert_raises(ActiveRecord::RecordNotFound) { @chat.reload }
  end

  test "destroy returns not found for nonexistent chat" do
    delete team_chat_url(@team, id: 12345), headers: auth_as(@user)
    assert_response :not_found
  end

  test "destroy returns not found for other user's chat" do
    delete team_chat_url(@other_team, @other_chat), headers: auth_as(@user)
    assert_response :not_found
  end
end
