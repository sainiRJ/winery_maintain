class VineyardBlocksAssistantController < ApplicationController
  include StreamingResponse

  before_action :set_team
  before_action :set_vineyard_block, only: [ :create ]
  before_action :authorize_team_member

  def create
    set_streaming_headers

    begin
      if params[:chat_id].present?
        continue_chat(params[:chat_id])
      else
        start_new_chat
      end
    rescue => e
      send_error(e.message)
    ensure
      response.stream.close
    end
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_vineyard_block
    if params[:chat_id].present?
      # When adding message to existing chat
      chat = @team.chats.where(user: current_user).find(params[:chat_id])
      @vineyard_block = chat.vineyard_block if chat.vineyard_block.present?
    elsif params[:vineyard_block_id].present?
      # When creating a new wine batch chat
      @vineyard_block = @team.vineyard_blocks.find(params[:vineyard_block_id])
    end
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  # MARK: SSE helpers

  def sse_send_chat(chat)
    send_json({
      type: "chat",
      chat: {
        # NB: This must match the _chat.json.jbuilder partial
        id: chat.id,
        created_at: chat.created_at,
        updated_at: chat.updated_at,
        title: chat.title,
        vineyard_block_id: chat.vineyard_block_id
      }
    }, event: "chat")
  end

  def sse_send_text_delta(delta)
    send_json({ type: "text_delta", delta: }, event: "text_delta")
  end

  def sse_send_text(text)
    send_json({ type: "text", text: }, event: "text")
  end

  def sse_send_tool_result(result)
    send_json({ type: "tool_result", result: }, event: "tool_result")
  end

  # MARK: LLM helpers

  def llm_service
    @llm_service ||= AnthropicLlmService.new(api_key_type: :chat)
    # @llm_service ||= DummyLlmService.new
  end

  def start_new_chat
    text = params[:message]
    images_present = params[:images].present?

    if text.blank?
      if images_present
        text = "Analyze the images"
      else
        params.require(:message)
      end
    end

    if images_present && @vineyard_block.present?
      existing_chat = @team.chats.where(user: current_user, vineyard_block_id: @vineyard_block.id)
                           .joins(:messages)
                           .where(chat_messages: { has_image: true })
                           .first

      if existing_chat
        # Continue existing conversation with images
        continue_chat(existing_chat.id)
        return
      end
    end

    chat_attributes = {
      system_prompt: create_system_prompt,
      title: "Chat with Brix about #{@vineyard_block.name} on #{Time.current.strftime("%B %Y")}",
      team: @team
    }

    # Add vineyard block if present
    chat_attributes[:vineyard_block] = @vineyard_block if @vineyard_block.present?
    chat = current_user.chats.create!(chat_attributes)


    # First event is the chat object's meta
    sse_send_chat(chat)

    # Don't send contextual initial message for vineyard block chats
    # They auto-send "help" and get LLM response instead

    # Send the user's message (which will generate the contextual response)
     send_user_message(chat, text, get_images_from_params)
  end

  def continue_chat(chat_id)
    text = params[:message]
    images_present = params[:images].present?

    if text.blank?
      if images_present
        text = "Analyze the images"
      else
        params.require(:message)
      end
    end
    chat = @team.chats.where(user: current_user)
      .includes(:messages)
      .find(chat_id)

    send_user_message(chat, text, get_images_from_params)
  end

  def create_system_prompt
    # TODO: use experience level
    report = VineyardBlockReportService.generate(@vineyard_block)
    team_context = TeamProfileContextService.new(@team).generate_context
    
    prompt = <<~PROMPT
      #{@team.ensure_config.vineyard_block_chat_system_prompt}

      #{team_context}#{report}

      zipcode: #{@vineyard_block.zipcode}
      Today is #{Date.today.strftime('%Y-%m-%d')}

      MEASUREMENT DETECTION:
      NEW measurement signals: "just measured", "it's X", "shows X", "reading is X", "I measured"
      → STEP 1: Check if similar measurement already exists in the report data
      → STEP 2: If duplicate found, inform user and DON'T log
      → STEP 3: If truly new, ask "Should I log this measurement?" and WAIT for confirmation
      → STEP 4: ONLY use log_measurement tool AFTER user says "yes" or "log it"

      PAST measurements: "last time", "previously", "what was", "recall"
      → Discuss existing data, don't create new

      FUTURE: "should I", "need to", "going to", "plan to"
      → Create measurement_work_order

      NEW sensory (vineyard): "just checked", "berries look", "smell", "appears", "noticed", "inspected"
      → MANDATORY: Ask "Should I log this sensory observation?" and WAIT for user confirmation
      → ONLY use log_sensory_evaluation tool AFTER user says "yes" or "log it"

      CRITICAL: NEVER call log_measurement or log_sensory_evaluation without explicit user confirmation first.
    PROMPT

    prompt
  end

  # Send the user's message to the LLM with the current chat history.
  #
  # This message initiates a new LLM interaction turn, that might result in a
  # simple LLM text reponse or tool calls. If there are no tool calls, the turn
  # ends with the LLM response. If tool calls are executed, this method will
  # execute the tool calls and send the results back to the LLM before ending
  # turn.
  #
  # User message, resulting assistant responses, and any resulting tool calls
  # are saved to the chat history only when the response successfully completes
  # (otherwise everything is discarded).
  def send_user_message(chat, content, images = nil)
    context_images = []
    if @vineyard_block
      image_gatherer = LlmImageGathererService.new(@vineyard_block, chat)
      context_images = image_gatherer.gather_images
    end
    user_msg = chat.build_user_msg(content, images: images)
    history = chat.messages + [ user_msg ] + context_images

    # NB: assumption that the LLM will return at most a text content block.
    assistant_text = nil
    tool_results = []


    llm_service.send_message(
      system: chat.system_prompt,
      history:,
      allowed_tools: Assistant::ToolsVineyard::WORK_ORDERS + Assistant::ToolsTeamProfile::ALL
    ) do |text_delta, text_block, tool_call, done|
      if text_delta.present?
        sse_send_text_delta(text_delta)

      elsif text_block.present?
        sse_send_text(text_block)
        assistant_text = text_block

      elsif tool_call.present?
        begin
          result = run_tool(tool_call)
          tool_results << result
        rescue => e
          Rails.logger.error("Error running tool #{tool_call.name}: #{e.message}")
          result = Assistant::ToolCallResult.error(tool_call, e.message)
          tool_results << result
        end
        sse_send_tool_result(Assistant::ToolsVineyard.human_friendly_tool_call_result(result))

      end

      if done
        # If there are any tool calls/results, we need to send them to the LLM
        # again to get the response before ending this LLM interaction turn.
        if tool_results.any?
          send_tool_use_result_msg(
            chat,
            user_msg:,
            tool_use_msg: chat.build_tool_msg(assistant_text, tool_results),
            images: images
          )
        else
          # Otherwise, the LLM interaction turn is complete and we need to
          # transactionally update the chat history.
          ActiveRecord::Base.transaction do
            user_msg.save!
            assistant_msg = chat.create_assistant_msg!(assistant_text)
            assistant_msg.update(has_image: true) if images.present?
          end
        end
      end
    end
  end

  def send_tool_use_result_msg(
    chat,
    user_msg:,
    tool_use_msg:,
    images: nil
  )
    # Combine temporary history (messages from current interaction that have not
    # yet been saved to the chat history) with existing chat history.
    tmp_history = [ user_msg, tool_use_msg ]
    history = chat.messages + tmp_history

    # This is the final LLM response that ends this interaction turn.
    assistant_post_tool_use_msg = nil

    llm_service.send_message(
      system: chat.system_prompt,
      history:,
      allowed_tools: [] # No tools allowed, we're sending tool results.
    ) do |text_delta, text_block, _, done|
      if text_delta.present?
        sse_send_text_delta(text_delta)

      elsif text_block.present?
        full_text = text_block.strip
        sse_send_text(full_text)
        assistant_post_tool_use_msg = chat.build_assistant_msg(full_text)
      end

      if done
        # LLM interaction turn is complete; atomically update chat history with
        # all messages from this interaction.
        ActiveRecord::Base.transaction do
          user_msg.save!
          tool_use_msg.save!
          assistant_post_tool_use_msg.save! if assistant_post_tool_use_msg.present?
          if images.present? && assistant_post_tool_use_msg.present?
            assistant_post_tool_use_msg.update(has_image: true)
          end
        end
      end
    end
  end

  # Execute the specified Assistant::ToolCall and return an
  # Assistant::ToolCallResult.
  def run_tool(tool_call)
    # Auto-inject vineyard_block_id if missing and available
    if @vineyard_block && tool_call.arguments["vineyard_block_id"].blank?
      tool_call.arguments["vineyard_block_id"] = @vineyard_block.id
    end

    case tool_call.name
    when Assistant::ToolsVineyard::GENERIC_WORK_ORDER_NAME
      create_generic_work_order(tool_call)
    when Assistant::ToolsVineyard::MEASUREMENT_WORK_ORDER_NAME
      create_measurement_work_order(tool_call)
    when Assistant::ToolsVineyard::ADDITIVE_WORK_ORDER_NAME
      create_additive_work_order(tool_call)
    when Assistant::ToolsVineyard::SENSORY_EVALUATION_WORK_ORDER_NAME
      create_sensory_evaluation_work_order(tool_call)
    when Assistant::ToolsVineyard::WEATHER_INFORMATION_TOOL_NAME
      get_weather_information(tool_call)
    when Assistant::ToolsVineyard::LOG_MEASUREMENT_NAME
      log_measurement(tool_call)
    when Assistant::ToolsVineyard::LOG_SENSORY_EVALUATION_NAME
      log_sensory_evaluation(tool_call)
    when Assistant::ToolsTeamProfile::UPDATE_FIELD_NAME
      update_team_profile_field(tool_call)
    when Assistant::ToolsTeamProfile::UPDATE_SECTION_NAME
      update_team_profile_section(tool_call)
    when Assistant::ToolsTeamProfile::ADD_TO_ARRAY_NAME
      add_to_team_profile_array(tool_call)
    when Assistant::ToolsTeamProfile::REMOVE_FROM_ARRAY_NAME
      remove_from_team_profile_array(tool_call)
    else
      Assistant::ToolCallResult.error(
        tool_call,
        "Unsupported tool: #{tool_call.name}"
      )
    end
  rescue StandardError => e
    Rails.logger.error("Error executing tool call #{tool_call.name}: #{e.message}")
    Rails.logger.error(e.backtrace.join("\n"))
    Assistant::ToolCallResult.error(tool_call, e.message)
  end

  private

  # Creates a generic work order without any specific resource association
  def create_generic_work_order(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "title", "description", "target_date" ]
    )

    work_order = @team.work_orders.create!(
      type: WorkOrders::GenericWorkOrder.name,
      title: args["title"],
      description: args["description"],
      target_date: parse_date(args["target_date"]),
      status: "pending",
      creator: current_user,
      workable: @vineyard_block,
    )

    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order })
  end



  # Creates a measurement work order associated with a wine batch
  def create_measurement_work_order(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "title", "description", "target_date", "vineyard_block_id", "required_measurements" ]
    )

    vineyard_block = @team.vineyard_blocks.find_by(id: args["vineyard_block_id"])
    unless vineyard_block
      return Assistant::ToolCallResult.error(
        tool_call,
        "vineyard block with ID #{args['vineyard_block_id']} not found"
      )
    end

    work_order = @team.work_orders.create!(
      type: WorkOrders::MeasurementWorkOrder.name,
      title: args["title"],
      description: args["description"],
      target_date: parse_date(args["target_date"]),
      status: "pending",
      creator: current_user,
      workable: vineyard_block,
      details: {
        required_measurements: args["required_measurements"]
      }
    )

    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order })
  end

  # Creates an additive work order associated with a wine batch
  def create_additive_work_order(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "title", "description", "target_date", "vineyard_block_id", "additive_type", "additive_unit", "additive_amount" ]
    )

    vineyard_block = @team.vineyard_blocks.find_by(id: args["vineyard_block_id"])
    unless vineyard_block
      return Assistant::ToolCallResult.error(
        tool_call,
        "vineyard block with ID #{args['vineyard_block_id']} not found"
      )
    end

    work_order = @team.work_orders.create!(
      type: WorkOrders::AdditiveWorkOrder.name,
      title: args["title"],
      description: args["description"],
      target_date: parse_date(args["target_date"]),
      status: "pending",
      creator: current_user,
      workable: vineyard_block,
      details: {
        additive_type: args["additive_type"],
        additive_unit: args["additive_unit"],
        additive_amount: args["additive_amount"]
      }
    )

    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order })
  end

  # Creates an sensory evaluation work order associated with a vineyard block
  def create_sensory_evaluation_work_order(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "title", "description", "target_date", "vineyard_block_id" ]
    )

    vineyard_block = @team.vineyard_blocks.find_by(id: args["vineyard_block_id"])
    unless vineyard_block
      return Assistant::ToolCallResult.error(
        tool_call,
        "vineyard block with ID #{args['vineyard_block_id']} not found"
      )
    end

    work_order = @team.work_orders.create!(
      type: WorkOrders::SensoryEvaluationWorkOrder.name,
      title: args["title"],
      description: args["description"],
      target_date: parse_date(args["target_date"]),
      status: "pending",
      creator: current_user,
      workable: vineyard_block,
      details: {
        taste: args["taste"],
        smell: args["smell"],
        touch: args["touch"],
        appearance: args["appearance"]
      }
    )

    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order })
  end

   # Get the Weather information
   def get_weather_information(tool_call)
      unless @vineyard_block&.zipcode.present?
        return Assistant::ToolCallResult.error(tool_call, "No zipcode found for vineyard block.")
      end

      begin
        weather_data = WeatherService.fetch_current_weather(@vineyard_block.zipcode)

        if weather_data.blank?
          return Assistant::ToolCallResult.error(tool_call, "No weather data available for #{@vineyard_block.zipcode}.")
        end

        summary = <<~WEATHER
          Weather for #{@vineyard_block.name} (Zipcode: #{@vineyard_block.zipcode}):

          - Temperature: #{weather_data[:temperature]}°C
          - Humidity: #{weather_data[:humidity]}%
          - Wind Speed: #{weather_data[:wind_speed]} km/h
          - Conditions: #{weather_data[:conditions]}
        WEATHER

        Assistant::ToolCallResult.success(tool_call, summary.strip)
      rescue => e
        Rails.logger.error("Weather fetch error: #{e.message}")
        Assistant::ToolCallResult.error(tool_call, "Error fetching weather: #{e.message}")
      end
    end

  # Logs a measurement directly to the database
  def log_measurement(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "vineyard_block_id", "measurement_type", "measurement_value" ]
    )

    vineyard_block = @team.vineyard_blocks.find_by(id: args["vineyard_block_id"])
    unless vineyard_block
      return Assistant::ToolCallResult.error(
        tool_call,
        "Vineyard block with ID #{args['vineyard_block_id']} not found"
      )
    end

    # Parse measured_at or default to current time
    measured_at = if args["measured_at"].present?
      parse_time_in_team_timezone(args["measured_at"], @team) || Time.current
    else
      Time.current
    end

    # Create the measurement
    measurement = @team.measurements.build(
      measurable: vineyard_block,
      user: current_user,
      measured_at: measured_at,
      measurements: { args["measurement_type"] => args["measurement_value"] }
    )

    if measurement.save
      Assistant::ToolCallResult.success(tool_call, { message: "Measurement logged successfully", id: measurement.id })
    else
      Assistant::ToolCallResult.error(tool_call, measurement.errors.full_messages.join(", "))
    end
  end

  # Logs a sensory evaluation directly to the database
  def log_sensory_evaluation(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "vineyard_block_id", "evaluations" ]
    )

    vineyard_block = @team.vineyard_blocks.find_by(id: args["vineyard_block_id"])
    unless vineyard_block
      return Assistant::ToolCallResult.error(
        tool_call,
        "Vineyard block with ID #{args['vineyard_block_id']} not found"
      )
    end

    # Parse evaluated_at or default to current time
    evaluated_at = if args["evaluated_at"].present?
      parse_time_in_team_timezone(args["evaluated_at"], @team) || Time.current
    else
      Time.current
    end

    # Create the sensory evaluation
    sensory_evaluation = @team.sensory_evaluations.build(
      evaluable: vineyard_block,
      user: current_user,
      evaluated_at: evaluated_at,
      evaluations: args["evaluations"]
    )

    if sensory_evaluation.save
      Assistant::ToolCallResult.success(tool_call, { message: "Sensory evaluation logged successfully", id: sensory_evaluation.id })
    else
      Assistant::ToolCallResult.error(tool_call, sensory_evaluation.errors.full_messages.join(", "))
    end
  end

  # MARK: Team Profile tool implementations

  def update_team_profile_field(tool_call)
    args = tool_call.arguments
    result = TeamProfileService.update_field(
      @team,
      args["section_key"],
      args["field_name"],
      args["value"]
    )

    if result[:success]
      Assistant::ToolCallResult.success(tool_call, "Field updated successfully")
    else
      Assistant::ToolCallResult.error(tool_call, result[:error])
    end
  end

  def update_team_profile_section(tool_call)
    args = tool_call.arguments
    result = TeamProfileService.update_section(
      @team,
      args["section_key"],
      args["field_updates"]
    )

    if result[:success]
      Assistant::ToolCallResult.success(tool_call, "Section updated successfully")
    else
      Assistant::ToolCallResult.error(tool_call, result[:error])
    end
  end

  def add_to_team_profile_array(tool_call)
    args = tool_call.arguments
    result = TeamProfileService.add_to_array_field(
      @team,
      args["section_key"],
      args["field_name"],
      args["value"]
    )

    if result[:success]
      Assistant::ToolCallResult.success(tool_call, "Value added to array successfully")
    else
      Assistant::ToolCallResult.error(tool_call, result[:error])
    end
  end

  def remove_from_team_profile_array(tool_call)
    args = tool_call.arguments
    result = TeamProfileService.remove_from_array_field(
      @team,
      args["section_key"],
      args["field_name"],
      args["value"]
    )

    if result[:success]
      Assistant::ToolCallResult.success(tool_call, "Value removed from array successfully")
    else
      Assistant::ToolCallResult.error(tool_call, result[:error])
    end
  end

  # Helper methods
  def validate_required_args!(args, required_keys)
    missing_keys = required_keys.select { |key| args[key].blank? }
    raise ArgumentError, "Missing required arguments: #{missing_keys.join(', ')}" if missing_keys.any?
  end

  def parse_date(date_string)
    # Always parse as date first, then add current time
    date = Date.parse(date_string.to_s)
    current_time = Time.current
    Time.utc(date.year, date.month, date.day, current_time.hour, current_time.min, current_time.sec)
  rescue Date::Error
    raise ArgumentError, "Invalid date format: #{date_string}. Expected format: YYYY-MM-DD"
  end

  def get_images_from_params
    params[:images] || []
  end
end
