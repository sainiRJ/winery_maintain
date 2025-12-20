# frozen_string_literal: true

class Assistant::ToolCallResult
  attr_reader :tool_call, :data, :error

  def self.success(tool_call, data)
    new(tool_call, data: data, error: nil)
  end

  def self.error(tool_call, error)
    new(tool_call, data: nil, error: error)
  end

  def initialize(tool_call, data: nil, error: nil)
    @tool_call = tool_call
    @data = data
    @error = error
  end

  def error?
    @error.present?
  end

  def success?
    !error?
  end
end
