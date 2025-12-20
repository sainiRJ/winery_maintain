require "test_helper"

class ChatTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_owner)

    @wine_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "post_fermentation",
      current_volume_liters: 600
    )
  end

  test "storing and retrieving different types of chat messages" do
    # Create a chat
    chat = Chat.create!(
      user: @user,
      team: @team,
      wine_batch: @wine_batch,
      system_prompt: "You are a helpful weather assistant.",
      title: "Weather Chat"
    )

    # 1. Create a user message
    chat.create_user_msg!("What's the temperature in San Francisco and New York City today?")

    # 2. Create an assistant message
    chat.create_assistant_msg!("I'll check the current temperature in San Francisco and New York City for you.")

    # 3. Create tool calls for weather information
    # First, create the tool call objects
    sf_tool_call = Assistant::ToolCall.new(
      id: "tool_call_1",
      name: "get_weather",
      arguments: { "location": "San Francisco" }
    )

    nyc_tool_call = Assistant::ToolCall.new(
      id: "tool_call_2",
      name: "get_weather",
      arguments: { "location": "New York City" }
    )

    # Create the tool call results
    sf_result = Assistant::ToolCallResult.success(
      sf_tool_call,
      { "temperature": 62, "unit": "F", "conditions": "Partly cloudy" }
    )

    nyc_result = Assistant::ToolCallResult.success(
      nyc_tool_call,
      { "temperature": 45, "unit": "F", "conditions": "Rainy" }
    )

    # Create the tool call message
    chat.create_tool_msg!(
      "Let me look that up for you...",
      [ sf_result, nyc_result ]
    )

    # 4. Create a final assistant message
    chat.create_assistant_msg!(
      "The current temperature in San Francisco is 62°F and partly cloudy. In New York City, it's 45°F and rainy. Any other cities you'd like to check the weather for?"
    )

    # Verify all messages were saved
    assert_equal 4, chat.messages.count

    # Verify the types of messages
    assert_equal ChatMessages::UserMessage.name, chat.messages.first.type
    assert_equal ChatMessages::AssistantMessage.name, chat.messages.second.type
    assert_equal ChatMessages::ToolUse.name, chat.messages.third.type
    assert_equal ChatMessages::AssistantMessage.name, chat.messages.fourth.type

    # Verify the content of messages
    assert_equal "What's the temperature in San Francisco and New York City today?", chat.messages.first.content
    assert_equal "I'll check the current temperature in San Francisco and New York City for you.", chat.messages.second.content
    assert_equal "Let me look that up for you...", chat.messages.third.content
    assert_equal "The current temperature in San Francisco is 62°F and partly cloudy. In New York City, it's 45°F and rainy. Any other cities you'd like to check the weather for?", chat.messages.fourth.content

    # Verify the tool call data
    tool_use_msg = chat.messages.third
    assert_instance_of ChatMessages::ToolUse, tool_use_msg

    # Check tool call results
    results = tool_use_msg.tool_call_results
    assert_equal 2, results.length

    # Check first tool call (San Francisco)
    assert_equal "tool_call_1", results.first.tool_call.id
    assert_equal "get_weather", results.first.tool_call.name
    assert_equal({ "location" => "San Francisco" }, results.first.tool_call.arguments)
    assert_equal({ "temperature" => 62, "unit" => "F", "conditions" => "Partly cloudy" }, results.first.data)
    assert results.first.success?

    # Check second tool call (New York City)
    assert_equal "tool_call_2", results.second.tool_call.id
    assert_equal "get_weather", results.second.tool_call.name
    assert_equal({ "location" => "New York City" }, results.second.tool_call.arguments)
    assert_equal({ "temperature" => 45, "unit" => "F", "conditions" => "Rainy" }, results.second.data)
    assert results.second.success?

    # Test LLM format conversion
    llm_format = tool_use_msg.to_llm_format
    assert_equal 2, llm_format.length
    tool_use_request = llm_format.first
    assert_equal "assistant", tool_use_request[:role]
    tool_use_first_content = tool_use_request[:content].first
    assert_equal "text", tool_use_first_content[:type]
    assert_equal "Let me look that up for you...", tool_use_first_content[:text]

    tool_use_second_content = tool_use_request[:content].second
    assert_equal "tool_use", tool_use_second_content[:type]
    assert_equal "tool_call_1", tool_use_second_content[:id]
    assert_equal "get_weather", tool_use_second_content[:name]
    assert_equal({ "location" => "San Francisco" }, tool_use_second_content[:input])

    tool_use_third_content = tool_use_request[:content].third
    assert_equal "tool_use", tool_use_third_content[:type]
    assert_equal "tool_call_2", tool_use_third_content[:id]
    assert_equal "get_weather", tool_use_third_content[:name]
    assert_equal({ "location" => "New York City" }, tool_use_third_content[:input])

    tool_results_content = llm_format.second
    assert_equal "user", tool_results_content[:role]
    assert_equal 2, tool_results_content[:content].length
    assert_equal "tool_result", tool_results_content[:content][0][:type]
    assert_equal "tool_call_1", tool_results_content[:content][0][:tool_use_id]
    expected_data = { "temperature" => 62, "unit" => "F", "conditions" => "Partly cloudy" }
    # Compare parsed JSON objects instead of string representation (to avoid field order issues)
    actual_data = JSON.parse(tool_results_content[:content][0][:content])
    assert_equal expected_data, actual_data
  end
end
