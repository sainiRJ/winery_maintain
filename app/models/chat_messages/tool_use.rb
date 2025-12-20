# A tool use message contains both the assistant's tool use request and the
# user's tool results response. Unlike UserMessage and AssistantMessage, this
# one represents a whole back-and-forth, not just a single message.
class ChatMessages::ToolUse < ChatMessage
  validates :tools, presence: true

  # Factory method to create a new ToolCall message from a list of ToolCallResult objects
  def self.from_tool_call_results(chat, assistant_text, tool_call_results)
    # Transform each ToolCallResult into the hash format for storage
    tools_data = tool_call_results.map do |result|
      data = {
        "id" => result.tool_call.id,
        "name" => result.tool_call.name,
        "arguments" => result.tool_call.arguments
      }

      if result.success?
        data["data"] = result.data
      else
        data["error"] = result.error
      end

      data
    end

    ChatMessages::ToolUse.new(
      chat: chat,
      content: assistant_text || "",
      tools: tools_data
    )
  end

  # Returns an array of ToolCallResult objects (memoized)
  def tool_call_results
    @tool_call_results ||= (tools || []).map do |tool_data|
      tool_call = Assistant::ToolCall.new(
        id: tool_data["id"],
        name: tool_data["name"],
        arguments: tool_data["arguments"]
      )

      if tool_data["error"].present?
        Assistant::ToolCallResult.error(tool_call, tool_data["error"])
      else
        Assistant::ToolCallResult.success(tool_call, tool_data["data"])
      end
    end
  end

  def to_llm_format
    assistant_text_content = nil
    if content.present?
      assistant_text_content = {
        type: "text",
        text: content
      }
    end

    [
      {
        role: "assistant",
        content: [
          assistant_text_content,
          *tool_call_results.map do |result|
            {
              type: "tool_use",
              id: result.tool_call.id,
              name: result.tool_call.name,
              input: result.tool_call.arguments
            }
          end
        ].compact # assistant text content might be nil
      },
      {
        role: "user",
        content: tool_call_results.map do |result|
          {
            type: "tool_result",
            tool_use_id: result.tool_call.id,
            content: result.success? ?
              result.data.to_json :
              "Error: #{result.error}"
          }
        end
      }
    ]
  end
end
