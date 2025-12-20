class TeamProfileAssistantController < ApplicationController
  include StreamingResponse

  before_action :set_team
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
        name: chat.name,
        created_at: chat.created_at,
        updated_at: chat.updated_at,
        user_id: chat.user_id,
        team_id: chat.team_id,
        vessel_id: chat.vessel_id,
        wine_batch_id: chat.wine_batch_id,
        vineyard_block_id: chat.vineyard_block_id
      }
    })
  end

  def sse_send_text(text)
    send_json({
      type: "text",
      text: text
    })
  end

  def sse_send_text_delta(delta)
    send_json({
      type: "text_delta",
      delta: delta
    })
  end

  def sse_send_tool_result(result)
    send_json({
      type: "tool_result",
      result: result
    })
  end

  def send_error(message)
    send_json({
      type: "error",
      message: message
    })
  end

  def send_json(data)
    response.stream.write("data: #{data.to_json}\n\n")
  end

  def set_streaming_headers
    response.headers['Content-Type'] = 'text/event-stream'
    response.headers['Cache-Control'] = 'no-cache'
    response.headers['Connection'] = 'keep-alive'
  end

  # MARK: Chat management

  def start_new_chat
    chat = @team.chats.create!(
      user: current_user,
      name: "Team Profile Chat"
    )

    sse_send_chat(chat)
    send_contextual_initial_message(chat)

    # Send the user's message (which will generate the contextual response)
    send_user_message(chat, params[:message], get_images_from_params)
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
    team_context = TeamProfileContextService.new(@team).generate_context
    
    prompt = <<~PROMPT
      #{@team.ensure_config.team_profile_chat_system_prompt}

      #{team_context}

      Today is #{Date.today.strftime('%Y-%m-%d')}
    PROMPT

    prompt
  end

  private

  def send_contextual_initial_message(chat)
    # Generate contextual initial message
    initial_message = begin
      "Hi! I'm here to help you manage your team profile. I can help you update information about your team, equipment, certifications, and more. What would you like to update today?"
    rescue => e
      Rails.logger.warn("Failed to generate contextual initial message: #{e.message}")
      "Hi! How can I help you with your team profile today?"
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
    user_msg = chat.build_user_msg(content, images: images)
    history = chat.messages + [ user_msg ]

    # NB: assumption that the LLM will return at most a text content block.
    assistant_text = nil
    tool_results = []

    llm_service.send_message(
      system: chat.system_prompt,
      history:,
      allowed_tools: Assistant::ToolsTeamProfile::ALL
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
        sse_send_tool_result(Assistant::ToolsTeamProfile.human_friendly_tool_call_result(result))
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

      elsif done
        # Transactionally save all messages from this interaction turn.
        ActiveRecord::Base.transaction do
          user_msg.save!
          tool_use_msg.save!
          assistant_post_tool_use_msg.save!
          assistant_post_tool_use_msg.update(has_image: true) if images.present?
        end
      end
    end
  end

  def run_tool(tool_call)
    case tool_call.name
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
    Rails.logger.error("Error in run_tool: #{e.message}")
    Assistant::ToolCallResult.error(tool_call, e.message)
  end

  # MARK: Tool implementations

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

  def get_images_from_params
    return [] unless params[:images].present?
    
    params[:images].map do |image_param|
      {
        data: image_param[:data],
        media_type: image_param[:media_type]
      }
    end
  end

  def llm_service
    @llm_service ||= LlmService.new
  end
end
