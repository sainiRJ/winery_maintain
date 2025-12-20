class VesselsAssistantController < ApplicationController
  include StreamingResponse

  before_action :set_team
  before_action :set_vessel, only: [ :create ]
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

  def set_vessel
    if params[:chat_id].present?
      chat = @team.chats.where(user: current_user).find(params[:chat_id])
      @vessel = chat.vessel if chat.vessel.present?
    elsif params[:vessel_id].present?
      @vessel = @team.vessels.find(params[:vessel_id])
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
        vessel_id: chat.vessel_id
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

    if images_present && @vessel.present?
      existing_chat = @team.chats.where(user: current_user, vessel_id: @vessel.id)
                           .joins(:messages)
                           .where(chat_messages: { has_image: true })
                           .first

      if existing_chat
        continue_chat(existing_chat.id)
        return
      end
    end

    chat_attributes = {
      system_prompt: create_system_prompt,
      title: "Chat with Brix about #{@vessel.name} on #{Time.current.strftime("%B %Y")}",
      team: @team
    }

    # Add vessel if present
    chat_attributes[:vessel] = @vessel if @vessel.present?
    chat = current_user.chats.create!(chat_attributes)

    # First event is the chat object's meta
    sse_send_chat(chat)


    # If the message is "help", send contextual initial message first
    if text.strip.downcase == "help"
      send_contextual_initial_message(chat)
    end

    send_user_message(chat, text)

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

    sse_send_chat(chat)
    send_user_message(chat, text, get_images_from_params)
  end

  def create_system_prompt
    report = VesselReportService.generate(@vessel)
    team_context = TeamProfileContextService.new(@team).generate_context
    
    prompt = <<~PROMPT
      #{@team.ensure_config.vessel_chat_system_prompt}

      #{team_context}#{report}

      Today is #{Date.today.strftime('%Y-%m-%d')}
    PROMPT

    prompt
  end

  private

  def send_contextual_initial_message(chat)
    # Generate contextual initial message
    initial_message = begin
      ContextualInitialMessageService.generate_message(@vessel)
    rescue => e
      Rails.logger.warn("Failed to generate contextual initial message: #{e.message}")
      "Hi! How can I help you with #{@vessel.name} today?"
    end

    # Save the assistant message to chat history in a transaction
    begin
      ActiveRecord::Base.transaction do
        chat.create_assistant_msg!(initial_message)
      end
      
      # Send the initial message as Brix's first message
      sse_send_text(initial_message)
    rescue => e
      Rails.logger.error("Failed to save contextual initial message: #{e.message}")
      # Don't send the message if we can't save it to maintain consistency
    end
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
    if @vessel
      image_gatherer = LlmImageGathererService.new(@vessel, chat)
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
      allowed_tools: Assistant::ToolsVessel::WORK_ORDERS + Assistant::ToolsTeamProfile::ALL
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
        sse_send_tool_result(Assistant::ToolsVessel.human_friendly_tool_call_result(result))
      end

      if done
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
            if assistant_text.present?
              assistant_msg = chat.create_assistant_msg!(assistant_text)
              assistant_msg.update(has_image: true) if images.present?
            end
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
          if assistant_post_tool_use_msg.present?
            assistant_post_tool_use_msg.save!
            if images.present?
              assistant_post_tool_use_msg.update(has_image: true)
            end
          end
        end
      end
    end
  end

  # Execute the specified Assistant::ToolCall and return an
  # Assistant::ToolCallResult.
  def run_tool(tool_call)
    case tool_call.name
    when Assistant::ToolsVessel::VESSEL_MAINTENANCE_WORK_ORDER_NAME
      vessel_maintenance_work_order(tool_call)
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

  # Creates a vessel maintenance work order without any specific resource association
  def vessel_maintenance_work_order(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "title", "description", "target_date" ]
    )
    vessel = @vessel
    work_order = @team.work_orders.create!(
      type: WorkOrders::VesselMaintenanceWorkOrder.name,
      title: args["title"],
      description: args["description"],
      target_date: parse_date(args["target_date"]),
      status: "pending",
      creator: current_user,
      workable: vessel,
    )
    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order })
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
