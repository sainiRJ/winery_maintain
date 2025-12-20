# frozen_string_literal: true

# Represents a tool that can be used by the LLM
class Assistant::Tool
  attr_reader :name, :description, :parameters

  # Initialize a new Tool
  #
  # @param name [String] The name of the tool
  # @param description [String] A description of what the tool does
  # @param parameters [Hash] JSON Schema object defining the parameters
  def initialize(name:, description:, parameters:)
    @name = name
    @description = description
    @parameters = parameters
  end

  # Convert the tool to the format expected by Anthropic API
  #
  # @return [Hash] Tool definition in Anthropic API format
  def to_anthropic_format
    {
      name: name,
      description: description,
      input_schema: parameters
    }
  end
end
