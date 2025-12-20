require "test_helper"

class AnthropicLlmServiceTest < ActiveSupport::TestCase
  test "stream processor handles text and tool calls correctly" do
    # Track the callbacks received
    text_deltas = []
    text_blocks = []
    tool_calls = []
    done_signals = []

    # Create a processor with a callback that records all events
    processor = AnthropicLlmService::StreamProcessor.new do |text_delta, text_block, tool_call, done|
      text_deltas << text_delta if text_delta
      text_blocks << text_block if text_block
      tool_calls << tool_call if tool_call
      done_signals << done if done
    end

    # Read the fixture file line by line
    fixture_path = Rails.root.join("test/fixtures/files/claude_tool_call_with_text.txt")
    File.readlines(fixture_path).each do |line|
      # Parse each line as JSON and feed it to the processor
      data = JSON.parse(line)
      processor.process(data)
    end

    # Verify text deltas were received
    assert_not_empty text_deltas
    assert_equal "I", text_deltas.first

    # Verify text blocks were received
    assert_equal 1, text_blocks.length
    assert_includes text_blocks.first, "I'll help you create 2 generic work orders"

    # Verify tool calls were received
    assert_equal 2, tool_calls.length

    # Check first tool call
    assert_equal "create_measurement_work_order", tool_calls.first.name
    assert_equal "pH and Alcohol Measurement - Batch 5", tool_calls.first.arguments["title"]
    assert_equal "Take pH and alcohol percentage measurements for wine batch 5.", tool_calls.first.arguments["description"]
    assert_equal "2025-03-03", tool_calls.first.arguments["target_date"]
    assert_equal 5, tool_calls.first.arguments["wine_batch_id"]
    assert_equal [ "ph", "alcohol_percentage" ], tool_calls.first.arguments["required_measurements"]

    # Check second tool call
    assert_equal "create_generic_work_order", tool_calls.last.name
    assert_equal "Equipment Inspection", tool_calls.last.arguments["title"]
    assert_equal "2024-02-20", tool_calls.last.arguments["target_date"]

    # Verify done signal was received
    assert_equal 1, done_signals.length
    assert done_signals.first
  end
end
