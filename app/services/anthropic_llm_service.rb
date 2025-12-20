class AnthropicLlmService
  class Error < StandardError; end

  MAX_TOKENS = 8192
  CONVERSATION_MODEL = "claude-haiku-4-5"  # Claude Haiku 4.5 - near-frontier performance at 3x lower cost

  def initialize(access_token: nil, api_key_type: :chat)
    if access_token
      @client = Anthropic::Client.new(access_token:)
    else
      # Use specific API key based on type
      api_key = Rails.application.config.anthropic_api_keys[api_key_type]
      @client = Anthropic::Client.new(access_token: api_key)
    end
  end

  # Send a message to Claude and yield each response chunk
  #
  # @param history [Array<ChatMessage>] List of ChatMessage objects
  # @param system [String] System prompt
  # @yield [String] Chunks of the response text
  # @raise [Error] If the API request fails
  def send_message(history:, system: nil)
    raise Error, "Block required" unless block_given?

    # Convert ChatMessage objects to Anthropic API format.
    messages = history.map(&:to_llm_format).flatten

    parameters = {
      model: CONVERSATION_MODEL,
      system:,
      messages:,
      max_tokens: MAX_TOKENS,
      stream: Proc.new { |incremental_response, delta| yield delta },
      preprocess_stream: :text
    }
    Rails.logger.info("Anthropic API request parameters: #{parameters.except(:stream, :preprocess_stream).inspect}")
    begin
      result = @client.messages(parameters:)
      Rails.logger.info("Anthropic API response: #{result.inspect}")
      result
    rescue Faraday::BadRequestError => e
      Rails.logger.error("Anthropic API Faraday::BadRequestError: #{e.message}")
      Rails.logger.error("Anthropic 400 error body: #{e.response[:body]}")
      Rails.logger.error("Request parameters: #{parameters.except(:stream, :preprocess_stream).inspect}")
      raise Error, "Anthropic API 400 Bad Request: #{e.message} (check your system prompt and parameters)"
    rescue Anthropic::Error => e
      Rails.logger.error("Anthropic API error: #{e.message}")
      raise Error, "API request failed: #{e.message}"
    end
  end

  def send_message(history:, system: nil, allowed_tools: [])
    raise Error, "Block required" unless block_given?

    # Convert ChatMessage objects to Anthropic API format
    messages = history.map(&:to_llm_format).flatten
    # Prepare the tools for the API
    anthropic_tools = allowed_tools.map(&:to_anthropic_format)
    processor = StreamProcessor.new do |text_delta, text_block, tool_call, done|
      yield text_delta, text_block, tool_call, done
    end

    parameters = {
      model: CONVERSATION_MODEL,
      system: system,
      messages: messages,
      max_tokens: MAX_TOKENS,
      stream: Proc.new { |data| processor.process(data) }
    }

    if anthropic_tools.present?
      parameters[:tools] = anthropic_tools
    end

    Rails.logger.info("Anthropic API request parameters: #{parameters.except(:stream).inspect}")
    begin
      result = @client.messages(parameters:)
      Rails.logger.info("Anthropic API response: #{result.inspect}")
      result
    rescue Faraday::BadRequestError => e
      Rails.logger.error("Anthropic API Faraday::BadRequestError: #{e.message}")
      Rails.logger.error("Anthropic 400 error body: #{e.response[:body]}")
      Rails.logger.error("Request parameters: #{parameters.except(:stream).inspect}")
      raise Error, "Anthropic API 400 Bad Request: #{e.message} (check your system prompt and parameters)"
    rescue Anthropic::Error => e
      Rails.logger.error("Anthropic API error: #{e.message}")
      raise Error, "API request failed: #{e.message}"
    end
  end

  # StreamProcessor handles processing of the streaming response.
  #
  # It supports streaming text mixed in with tool calls.
  #
  # Supplied callback should accept 4 arguments:
  # 1. text_delta: String of text delta, as text chunks arrive (nil if no text
  #    is produced or if the current content block is a tool call)
  # 2. text_block: String of text, when the text content block finishes
  #   (nil unless the text content block is finished)
  # 3. tool_call: Hash of tool call, when a tool call is completed (nil if
  #   the current content block is a text block or if no tool call is
  #   completed)
  # 4. done: Boolean indicating if the stream is done (always false unless
  #   the stream is finished)
  class StreamProcessor
    def initialize(&callback)
      @callback = callback
      @text_blocks = {} # Hash to store text content by block index
      @tool_calls = {} # Hash to store all tool call data by index
    end

    def process(data)
      case data["type"]
      when "content_block_start"
        handle_content_block_start(data)
      when "content_block_delta"
        handle_content_block_delta(data)
      when "content_block_stop"
        handle_content_block_stop(data)
      when "message_delta"
        # No special handling needed
      when "message_stop"
        handle_message_stop
      end
    end

    private

    def handle_content_block_start(data)
      block_index = data["index"]
      content_block = data["content_block"]

      if content_block && content_block["type"] == "tool_use"
        # Initialize a new tool call
        @tool_calls[block_index] = {
          id: content_block["id"],
          name: content_block["name"],
          json_str: ""
        }
      else
        # Initialize a new text block
        @text_blocks[block_index] = ""
      end
    end

    def handle_content_block_delta(data)
      block_index = data["index"]
      delta = data["delta"]

      case delta["type"]
      when "text_delta"
        # Add to the text content for this block
        @text_blocks[block_index] ||= ""
        @text_blocks[block_index] += delta["text"]
        # Stream the text delta to the callback
        @callback.call(delta["text"], nil, nil, false)
      when "input_json_delta"
        # Add to the JSON string for this tool call
        if @tool_calls[block_index]
          @tool_calls[block_index][:json_str] += delta["partial_json"]
        end
      end
    end

    def handle_content_block_stop(data)
      block_index = data["index"]

      # Check if this is a text block
      if @text_blocks.key?(block_index)
        text_block = @text_blocks[block_index]
        @callback.call(nil, text_block, nil, false)
      # Check if this is a tool call block
      elsif @tool_calls.key?(block_index)
        tool_call = @tool_calls[block_index]
        parsed_tool_call = parse_tool_call(
          block_index,
          tool_call[:json_str],
          tool_call[:name],
          tool_call[:id]
        )
        if parsed_tool_call
          @callback.call(nil, nil, parsed_tool_call, false)
        else
          Rails.logger.error("Error parsing tool call at index #{block_index}: #{tool_call[:json_str]}")
        end
      end
    end

    def handle_message_stop
      # Signal completion, but don't send any tool calls (they were sent individually)
      @callback.call(nil, nil, nil, true)
    end

    def parse_tool_call(index, json_str, name, id)
      begin
        parsed_json = JSON.parse(json_str)

        Assistant::ToolCall.new(
          id: id || "unknown_id",
          name: name || parsed_json["name"] || "create_generic_work_order",
          arguments: parsed_json
        )
      rescue JSON::ParserError => e
        Rails.logger.error("Error parsing tool call JSON at index #{index}: #{e.message}")
        Rails.logger.error("JSON: #{json_str}")
        nil
      end
    end
  end
end
