# frozen_string_literal: true

# Represents a tool that can be used by the LLM
class Assistant::ToolCall
  attr_reader :id, :name, :arguments

  # Initialize a new Tool
  #
  # @param id [String] The id of the tool call
  # @param name [String] The name of the tool
  # @param arguments [Hash] The arguments of the tool call
  def initialize(id:, name:, arguments:)
    @id = id
    @name = name
    @arguments = arguments
  end

  # Convert the tool call to the format expected by Anthropic API
  #
  # @return [Hash] Tool call in Anthropic API format
  def to_anthropic_format
    {
      id: id,
      name: name,
      arguments: arguments
    }
  end
end
