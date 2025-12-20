class WineBatchAssistantController < ApplicationController
  include StreamingResponse

  before_action :set_team
  before_action :set_wine_batch, only: [ :create ]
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

  def set_wine_batch
    if params[:chat_id].present?
      # When adding message to existing chat
      chat = @team.chats.where(user: current_user).find(params[:chat_id])
      @wine_batch = chat.wine_batch if chat.wine_batch.present?
    elsif params[:wine_batch_id].present?
      # When creating a new wine batch chat
      @wine_batch = @team.wine_batches.find(params[:wine_batch_id])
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
        wine_batch_id: chat.wine_batch_id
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

    if images_present && @wine_batch.present?
      existing_chat = @team.chats.where(user: current_user, wine_batch_id: @wine_batch.id)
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
      title: "Chat with Brix about #{@wine_batch.name} on #{Time.current.strftime("%B %Y")}",
      team: @team
    }

    # Add wine batch if present
    chat_attributes[:wine_batch] = @wine_batch if @wine_batch.present?

    chat = current_user.chats.create!(chat_attributes)

    # First event is the chat object's meta
    sse_send_chat(chat)

    # Don't send contextual initial message for wine batch chats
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
    report = WineBatchReportService.generate(@wine_batch)
    team_context = TeamProfileContextService.new(@team).generate_context

    # Get current vessels with this wine batch and their utilization
    current_vessels_info = @wine_batch.current_vessels.map do |vessel|
      utilization = vessel.current_utilization_liters || 0
      capacity = vessel.capacity_liters || 0
      "- Vessel ID: #{vessel.id} | Name: #{vessel.name} | Location: #{vessel.location || 'N/A'} | Type: #{vessel.vessel_type} | Current Utilization: #{utilization}L | Capacity: #{capacity}L"
    end.join("\n")
    
    current_vessels_section = if current_vessels_info.present?
      <<~VESSELS
        ## Current Vessels for Wine Batch: #{@wine_batch.name}
        These vessels currently contain wine from this batch with their current utilization:
        #{current_vessels_info}
      VESSELS
    else
      "## Current Vessels\nNo vessels currently contain this wine batch."
    end

    # Get available empty vessels for transfer destination selection
    available_vessels = @team.vessels.includes(:current_wine_batch).where(current_wine_batch_id: nil)
    available_vessels_info = if available_vessels.any?
      available_vessels.map do |vessel|
        capabilities = []
        capabilities << "ferment" if vessel.can_ferment?
        capabilities << "age" if vessel.can_age?
        capabilities << "blend" if vessel.can_blend?
        capabilities << "store" if vessel.can_store?
        
        vessel_line = "- Vessel ID: #{vessel.id} | Name: #{vessel.name} | Location: #{vessel.location || 'N/A'} | Type: #{vessel.vessel_type} | Capacity: #{vessel.capacity_liters}L"
        vessel_line += " | Capabilities: #{capabilities.join(', ')}" if capabilities.any?
        vessel_line
      end.join("\n")
    else
      "No available empty vessels found"
    end

    prompt = <<~PROMPT
      #{@team.ensure_config.wine_batch_chat_system_prompt}

      #{team_context}#{report}

      #{current_vessels_section}

      ## Available Empty Vessels for Transfers
      When creating transfer work orders, you have access to these empty vessels (current_wine_batch_id = null) that can be used as destinations:
      #{available_vessels_info}

      Today is #{Date.today.strftime('%Y-%m-%d')}

      ## Transfer Summary Rules
      - Always show per-destination transfer volume and final utilization for all transfer types
      - topping_off: Even distribution (total_input ÷ destinations), final utilization no change unless customized
        - When summarizing, show final utilization as the current value with "(unchanged)". Do NOT add the transfer volume to final utilization.
      - direct: Sequential fill, final utilization defaults to transfer volume for empty vessels
      - rack_and_return: Show temp vessel volumes, source vessels' final utilization = current_util - volume_given_out + volume_returned (default: returned = given_out, can customize returned volume)
      - Never mention internal fields (fill strategy). Never ask for per-vessel amounts for topping_off

      ## Measurement & Sensory Data Handling

      You have the ability to detect and log measurements/sensory evaluations directly from user conversations.

      **When user provides CURRENT/NEW MEASUREMENT + VALUE:**
      - Look for signals that the user just took a measurement: "just measured", "it's 3.7", "shows 12.5", "reading is", "I measured"
      - Ask for confirmation before logging: "I don't see this measurement in the logs - should I add it?"
      - Once confirmed, use the log_measurement tool to record it directly
      - If any details are missing (measurement type unclear), ask for clarification

      **When user mentions PAST/EXISTING measurements:**
      - Look for context suggesting they're referring to historical data: "last time", "previously", "what was", "recall", "history"
      - Action: Retrieve and discuss the existing data from the report (don't create new record)

      **When user mentions FUTURE measurements:**
      - Look for intent to take a measurement later: "should I", "need to", "want to", "going to", "plan to"
      - Action: Create a measurement_work_order for scheduling

      **When user provides CURRENT/NEW SENSORY OBSERVATIONS:**
      - Look for signals of fresh observations: "I just tasted", "smells like", "looks", "appears", "noticed"
      - Ask for confirmation: "I don't see these sensory details in the logs - should I add them?"
      - Once confirmed, use the log_sensory_evaluation tool
      - Sensory attributes include: taste, appearance, smell, touch

      **Important Guidelines:**
      - When in doubt about timing (new vs old vs future), ask the user to clarify
      - Always confirm before logging new data
      - Be conversational and natural in your confirmations
      - If observations seem concerning, suggest additional measurements to investigate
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
    if @wine_batch
      image_gatherer = LlmImageGathererService.new(@wine_batch, chat)
      context_images = image_gatherer.gather_images
    end
    user_msg = chat.build_user_msg(content, images: images)
    history = chat.messages + [ user_msg ] + context_images

    # NB: assumption that the LLM will return at most a text content block.
    assistant_text = nil
    tool_results = []

    llm_service.send_message(
      system: chat.system_prompt,
      history: history,
      allowed_tools: Assistant::Tools::WORK_ORDERS + Assistant::ToolsTeamProfile::ALL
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
        sse_send_tool_result(Assistant::Tools.human_friendly_tool_call_result(result))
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
    # Auto-inject wine_batch_id if missing and available
    if @wine_batch && tool_call.arguments["wine_batch_id"].blank?
      tool_call.arguments["wine_batch_id"] = @wine_batch.id
    end
    case tool_call.name
    when Assistant::Tools::GENERIC_WORK_ORDER_NAME
      create_generic_work_order(tool_call)
    when Assistant::Tools::TRANSFER_WORK_ORDER_NAME
      create_transfer_work_order(tool_call)
    when Assistant::Tools::DIRECT_TRANSFER_WORK_ORDER_NAME
      tool_call.arguments["transfer_type"] = "direct"
      create_transfer_work_order(tool_call)
    when Assistant::Tools::RACK_AND_RETURN_TRANSFER_WORK_ORDER_NAME
      tool_call.arguments["transfer_type"] = "rack_and_return"
      create_transfer_work_order(tool_call)
    when Assistant::Tools::TOPPING_OFF_TRANSFER_WORK_ORDER_NAME
      tool_call.arguments["transfer_type"] = "topping_off"
      create_transfer_work_order(tool_call)
    when Assistant::Tools::MEASUREMENT_WORK_ORDER_NAME
      create_measurement_work_order(tool_call)
    when Assistant::Tools::ADDITIVE_WORK_ORDER_NAME
      create_additive_work_order(tool_call)
    when Assistant::ToolsVineyard::SENSORY_EVALUATION_WORK_ORDER_NAME
      create_sensory_evaluation_work_order(tool_call)
    when Assistant::Tools::LOG_MEASUREMENT_NAME
      log_measurement(tool_call)
    when Assistant::Tools::LOG_SENSORY_EVALUATION_NAME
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
      workable: @wine_batch,
    )

    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order.id })
  end

  # Creates a transfer work order associated with a wine batch
  def create_transfer_work_order(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "description", "target_date", "wine_batch_id", "transfer_type", "source_vessels" ]
    )
    
    # Generate title from description/vessels if not provided
    if args["title"].blank?
      vessel_names = args["source_vessels"]&.map do |sv|
        vessel_id = sv["vessel_id"].to_i
        vessel = @team.vessels.find_by(id: vessel_id)
        vessel&.name
      end.compact.join(", ")
      
      transfer_type_label = case args["transfer_type"]
      when "direct"
        "Direct Transfer"
      when "rack_and_return"
        "Rack and Return"
      when "topping_off"
        "Topping Off"
      else
        "Transfer"
      end
      
      args["title"] = vessel_names.present? ? 
        "#{transfer_type_label} from #{vessel_names}" : 
        "#{transfer_type_label} Work Order"
    end

    wine_batch = @team.wine_batches.find_by(id: args["wine_batch_id"])
    unless wine_batch
      return Assistant::ToolCallResult.error(
        tool_call,
        "Wine batch with ID #{args['wine_batch_id']} not found"
      )
    end

    # Validate transfer type
    unless %w[direct rack_and_return topping_off].include?(args["transfer_type"])
      return Assistant::ToolCallResult.error(
        tool_call,
        "Invalid transfer_type. Must be one of: direct, rack_and_return, topping_off"
      )
    end

    # Validate source vessels
    if args["source_vessels"].blank? || !args["source_vessels"].is_a?(Array)
      return Assistant::ToolCallResult.error(
        tool_call,
        "source_vessels must be a non-empty array"
      )
    end

    # Validate and verify source vessels belong to the wine batch
    source_vessel_ids = []
    args["source_vessels"].each do |sv|
      vessel_id = sv["vessel_id"].to_i
      vessel = @team.vessels.find_by(id: vessel_id)
      unless vessel
        return Assistant::ToolCallResult.error(
          tool_call,
          "Source vessel #{vessel_id} not found"
        )
      end
      unless vessel.current_wine_batch_id == wine_batch.id
        return Assistant::ToolCallResult.error(
          tool_call,
          "Source vessel #{vessel_id} does not belong to wine batch #{wine_batch.id}"
        )
      end
      if sv["volume_liters"].to_f <= 0
        return Assistant::ToolCallResult.error(
          tool_call,
          "Source vessel #{vessel_id} must have a positive volume"
        )
      end
      if vessel.current_utilization_liters.to_f < sv["volume_liters"].to_f
        return Assistant::ToolCallResult.error(
          tool_call,
          "Source vessel #{vessel_id} has insufficient volume (has: #{vessel.current_utilization_liters}L, requested: #{sv['volume_liters']}L)"
        )
      end
      source_vessel_ids << vessel_id
    end

    # Calculate total input volume
    total_input_volume = args["source_vessels"].sum { |sv| sv["volume_liters"].to_f }

    transfer_type = args["transfer_type"]
    total_output_volume = 0

    if transfer_type == "direct"
      # Validate destination vessels (no per-vessel volumes required; we sequentially distribute)
      if args["destination_vessels"].blank? || !args["destination_vessels"].is_a?(Array)
        return Assistant::ToolCallResult.error(
          tool_call,
          "destination_vessels is required for direct transfers"
        )
      end

      # Fetch destination vessels (must be empty)
      dests = []
      args["destination_vessels"].each do |dv|
        vessel_id = dv["vessel_id"].to_i
        v = @team.vessels.find_by(id: vessel_id, current_wine_batch_id: nil)
        unless v
          return Assistant::ToolCallResult.error(
            tool_call,
            "Destination vessel #{vessel_id} must be empty (current_wine_batch_id = null) for direct transfers"
          )
        end
        dests << [vessel_id, v]
      end

      # Sequential distribution (default): fill each destination in provided order until input is exhausted
      remaining = total_input_volume.to_f
      assigned_volumes = {}
      dests.each do |vessel_id, v|
        break if remaining <= 0
        assignable = [remaining, v.capacity_liters.to_f].min
        assigned_volumes[vessel_id] = assignable
        remaining -= assignable
      end

      if remaining > 0.0001
        return Assistant::ToolCallResult.error(
          tool_call,
          "Total input volume (#{total_input_volume}L) exceeds combined destination capacity"
        )
      end

      # If user provided explicit per-destination volumes, honor them; otherwise, use sequential defaults.
      # Fallback: for direct transfers to empty vessels, if only final_utilization is provided, treat it as volume.
      has_explicit_volumes = args["destination_vessels"].any? { |dv| dv["volume_liters"].present? }
      has_only_final_utils = !has_explicit_volumes && args["destination_vessels"].any? { |dv| dv["final_utilization"].present? }

      if has_explicit_volumes || has_only_final_utils
        provided_sum = 0.0
        args["destination_vessels"].each do |dv|
          vessel_id = dv["vessel_id"].to_i
          v = dests.find { |(id, _)| id == vessel_id }&.last
          return Assistant::ToolCallResult.error(tool_call, "Destination vessel #{vessel_id} not found among validated destinations") unless v
          vol = if dv["volume_liters"].present?
            dv["volume_liters"].to_f
          elsif dv["final_utilization"].present?
            dv["final_utilization"].to_f
          else
            0.0
          end
          return Assistant::ToolCallResult.error(tool_call, "Destination vessel #{vessel_id} volume must be positive") if vol <= 0
          if vol > v.capacity_liters.to_f
            return Assistant::ToolCallResult.error(tool_call, "Destination vessel #{vessel_id} volume (#{vol}L) exceeds capacity (#{v.capacity_liters}L)")
          end
          provided_sum += vol
        end
        total_output_volume = provided_sum
      else
        total_output_volume = assigned_volumes.values.sum
      end

    elsif transfer_type == "rack_and_return"
      # Validate temporary vessels (allow multiple). They must be empty.
      if args["temporary_vessels"].blank? || !args["temporary_vessels"].is_a?(Array)
        return Assistant::ToolCallResult.error(
          tool_call,
          "temporary_vessels is required for rack_and_return transfers"
        )
      end

      temp_dests = []
      args["temporary_vessels"].each do |tv|
        tv_id = tv["vessel_id"].to_i
        v = @team.vessels.find_by(id: tv_id, current_wine_batch_id: nil)
        unless v
          return Assistant::ToolCallResult.error(
            tool_call,
            "Temporary vessel #{tv_id} must be empty for rack_and_return transfers"
          )
        end
        temp_dests << [tv_id, v]
      end

      # Determine temp volumes: use provided per-temp volumes if present; else assign sequentially across temp vessels by capacity
      provided_any_temp = args["temporary_vessels"].any? { |tv| tv["volume_liters"].present? }
      assigned_temp_volumes = {}
      if provided_any_temp
        sum_temp = 0.0
        args["temporary_vessels"].each do |tv|
          tv_id = tv["vessel_id"].to_i
          v = temp_dests.find { |(id, _)| id == tv_id }&.last
          return Assistant::ToolCallResult.error(tool_call, "Temporary vessel #{tv_id} not found among validated temporary vessels") unless v
          vol = tv["volume_liters"].to_f
          return Assistant::ToolCallResult.error(tool_call, "Temporary vessel #{tv_id} volume must be positive") if vol <= 0
          if vol > v.capacity_liters.to_f
            return Assistant::ToolCallResult.error(tool_call, "Temporary vessel #{tv_id} volume (#{vol}L) exceeds capacity (#{v.capacity_liters}L)")
          end
          assigned_temp_volumes[tv_id] = vol
          sum_temp += vol
        end
        if (sum_temp - total_input_volume.to_f).abs > 0.01
          return Assistant::ToolCallResult.error(
            tool_call,
            "Sum of temporary vessel volumes (#{sum_temp}L) must equal total input volume (#{total_input_volume}L)"
          )
        end
      else
        remaining = total_input_volume.to_f
        temp_dests.each do |tv_id, v|
          break if remaining <= 0
          assignable = [remaining, v.capacity_liters.to_f].min
          assigned_temp_volumes[tv_id] = assignable
          remaining -= assignable
        end
        if remaining > 0.0001
          return Assistant::ToolCallResult.error(
            tool_call,
            "Total input volume (#{total_input_volume}L) exceeds combined temporary capacity"
          )
        end
      end

      # Source vessels become destinations (get wine back)
      # If user customizes returned volumes via destination_vessels, use them; else output = input
      custom_returns = {}
      custom_final_utils = {}
      if args["destination_vessels"].is_a?(Array)
        args["destination_vessels"].each do |dv|
          vid = dv["vessel_id"].to_i
          custom_returns[vid] = dv["volume_liters"].to_f if dv["volume_liters"].present?
          custom_final_utils[vid] = dv["final_utilization"].to_f if dv["final_utilization"].present?
        end
      end

      if custom_returns.any?
        # Validate per-vessel capacities
        sum_returns = 0.0
        custom_returns.each do |vid, vol|
          v = @team.vessels.find_by(id: vid)
          return Assistant::ToolCallResult.error(tool_call, "Destination (source) vessel #{vid} not found") unless v
          return Assistant::ToolCallResult.error(tool_call, "Destination vessel #{vid} volume must be positive") if vol <= 0
          if vol > v.capacity_liters.to_f
            return Assistant::ToolCallResult.error(tool_call, "Destination vessel #{vid} volume (#{vol}L) exceeds capacity (#{v.capacity_liters}L)")
          end
          sum_returns += vol
        end
        total_output_volume = sum_returns
      else
        total_output_volume = total_input_volume
      end

    elsif transfer_type == "topping_off"
      # Validate destination vessels (no per-vessel volumes expected)
      if args["destination_vessels"].blank? || !args["destination_vessels"].is_a?(Array)
        return Assistant::ToolCallResult.error(
          tool_call,
          "destination_vessels is required for topping_off transfers"
        )
      end

      dest_ids = []
      args["destination_vessels"].each do |dv|
        vessel_id = dv["vessel_id"].to_i
        dest_ids << vessel_id

        if source_vessel_ids.include?(vessel_id)
          return Assistant::ToolCallResult.error(
            tool_call,
            "Destination vessel #{vessel_id} cannot be a source vessel for topping_off transfers"
          )
        end

        destination_vessel = @team.vessels.find_by(id: vessel_id, current_wine_batch_id: wine_batch.id)
        unless destination_vessel
          return Assistant::ToolCallResult.error(
            tool_call,
            "Destination vessel #{vessel_id} must belong to the same wine batch (#{wine_batch.id})"
          )
        end
      end

      # Determine distribution: use user-provided per-destination volumes if present; otherwise even distribution
      num_dests = dest_ids.length
      if num_dests <= 0
        return Assistant::ToolCallResult.error(
          tool_call,
          "At least one destination vessel is required for topping_off"
        )
      end

      provided_any = (args["destination_vessels"] || []).any? { |dv| dv["volume_liters"].present? }
      if provided_any
        provided_sum = 0.0
        args["destination_vessels"].each do |dv|
          vessel_id = dv["vessel_id"].to_i
          vol = dv["volume_liters"].to_f
          return Assistant::ToolCallResult.error(tool_call, "Destination vessel #{vessel_id} volume must be positive") if vol <= 0
          v = @team.vessels.find_by(id: vessel_id)
          if v && vol > v.capacity_liters.to_f
            return Assistant::ToolCallResult.error(tool_call, "Destination vessel #{vessel_id} volume (#{vol}L) exceeds capacity (#{v.capacity_liters}L)")
          end
          provided_sum += vol
        end

        # Ensure provided volumes equal total input for topping_off
        if (provided_sum - total_input_volume.to_f).abs > 0.01
          return Assistant::ToolCallResult.error(
            tool_call,
            "For topping_off, sum of destination volumes (#{provided_sum}L) must equal total input volume (#{total_input_volume}L)"
          )
        end
      else
        volume_per_vessel = (total_input_volume.to_f / num_dests.to_f)
      end

      # If user provided custom final utilizations, validate them only; otherwise default is no change to final utilization
      provided_finals = {}
      (args["destination_vessels"] || []).each do |dv|
        if dv["final_utilization"].present?
          provided_finals[dv["vessel_id"].to_i] = dv["final_utilization"].to_f
        end
      end

      # Validate capacities only for custom provided final utilizations
      dest_ids.each do |vessel_id|
        v = @team.vessels.find(vessel_id)
        if provided_finals.key?(vessel_id)
          final_util = provided_finals[vessel_id]
          if final_util > v.capacity_liters.to_f
            return Assistant::ToolCallResult.error(
              tool_call,
              "Destination vessel #{vessel_id} final utilization (#{final_util.round(2)}L) exceeds capacity (#{v.capacity_liters}L)"
            )
          end
        end
      end

      # For topping_off, output equals input (all distributed). If user provided volumes, use their sum.
      total_output_volume = provided_any ? (args["destination_vessels"].sum { |dv| dv["volume_liters"].to_f }) : total_input_volume
    end

    # Handle volume loss (optional)
    volume_loss = nil
    if args["volume_loss"].present?
      volume_loss = args["volume_loss"].to_f
      if volume_loss < 0
        return Assistant::ToolCallResult.error(
          tool_call,
          "Volume loss cannot be negative"
        )
      end
    end

    # Create the work order
    work_order = @team.work_orders.build(
      type: WorkOrders::TransferWineBatchWorkOrder.name,
      title: args["title"],
      description: args["description"],
      target_date: parse_date(args["target_date"]),
      status: "pending",
      creator: current_user,
      workable: wine_batch
    )

    # Create transfer detail
    work_order.build_work_order_transfer_detail(
      transfer_type: transfer_type,
      fill_strategy: transfer_type == "topping_off" ? "custom" : "sequential",
      total_input_volume_liters: total_input_volume,
      total_output_volume_liters: total_output_volume,
      volume_loss: volume_loss || 0,
      notes: args["notes"]
    )

    # Create source vessel records
    args["source_vessels"].each do |sv|
      vessel_id = sv["vessel_id"].to_i
      
      work_order.work_order_transfer_vessels.build(
        vessel_id: vessel_id,
        wine_batch_id: wine_batch.id,
        role: "source",
        volume_liters: sv["volume_liters"].to_f,
        is_completed: false
      )
    end

    # Create destination vessel records (for direct and topping_off)
    if transfer_type != "rack_and_return" && args["destination_vessels"].present?
      if transfer_type == "topping_off"
        # Distribution: even by default, but allow explicit per-destination volumes; final utilization remains unchanged unless customized
        args["destination_vessels"].each do |dv|
          vessel_id = dv["vessel_id"].to_i
          destination_vessel = @team.vessels.find_by(id: vessel_id)
          current_util = destination_vessel&.current_utilization_liters.to_f || 0
          volume = if dv["volume_liters"].present?
            dv["volume_liters"].to_f
          else
            volume_per_vessel
          end
          final_util = dv["final_utilization"].present? ? dv["final_utilization"].to_f : current_util

          work_order.work_order_transfer_vessels.build(
            vessel_id: vessel_id,
            wine_batch_id: wine_batch.id,
            role: "destination",
            volume_liters: volume,
            final_utilization: final_util,
            is_completed: false
          )
        end
      else
        # direct: use provided per-destination volume if present, else sequential default
        args["destination_vessels"].each do |dv|
          vessel_id = dv["vessel_id"].to_i
          destination_vessel = @team.vessels.find_by(id: vessel_id)
          # Effective volume: explicit volume_liters if provided; otherwise, for empty vessels use final_utilization; else sequential assignment
          volume = if dv["volume_liters"].present?
            dv["volume_liters"].to_f
          elsif dv["final_utilization"].present?
            dv["final_utilization"].to_f
          else
            assigned_volumes[vessel_id] || 0.0
          end
          # final utilization: explicit if provided; otherwise default to volume for empty vessels
          final_util = dv["final_utilization"].present? ? dv["final_utilization"].to_f : volume

          work_order.work_order_transfer_vessels.build(
            vessel_id: vessel_id,
            wine_batch_id: wine_batch.id,
            role: "destination",
            volume_liters: volume,
            final_utilization: final_util,
            is_completed: false
          )
        end
      end
    end

    # Create temporary vessel records (for rack_and_return), using assigned_temp_volumes if available
    if transfer_type == "rack_and_return" && args["temporary_vessels"].present?
      args["temporary_vessels"].each do |tv|
        vessel_id = tv["vessel_id"].to_i
        vol = assigned_temp_volumes[vessel_id] || tv["volume_liters"].to_f
        work_order.work_order_transfer_vessels.build(
          vessel_id: vessel_id,
          wine_batch_id: wine_batch.id, # Store in work order record only, not assigned to vessel
          role: "temporary",
          volume_liters: vol,
          is_completed: false
        )
      end
    end

    # For rack_and_return, source vessels also become destination vessels (get wine back)
    if transfer_type == "rack_and_return"
      args["source_vessels"].each do |sv|
        vessel_id = sv["vessel_id"].to_i
        source_vessel = @team.vessels.find_by(id: vessel_id)
        current_util = source_vessel.current_utilization_liters.to_f
        given_out = sv["volume_liters"].to_f
        returned = custom_returns.key?(vessel_id) ? custom_returns[vessel_id] : given_out

        # final utilization: explicit override if provided; else compute by rule
        computed_final = current_util - given_out + returned
        final_util = custom_final_utils.key?(vessel_id) ? custom_final_utils[vessel_id] : computed_final

        work_order.work_order_transfer_vessels.build(
          vessel_id: vessel_id,
          wine_batch_id: wine_batch.id,
          role: "destination",
          volume_liters: returned,
          final_utilization: final_util,
          is_completed: false
        )
      end
    end

    # Validate future_state if provided
    if args["future_state"].present?
      valid_states = WineBatch.states.keys
      unless valid_states.include?(args["future_state"])
        return Assistant::ToolCallResult.error(
          tool_call,
          "Invalid future_state: #{args['future_state']}. Valid states are: #{valid_states.join(', ')}"
        )
      end
    end

    # Create wine batch association
    future_state = args["future_state"].presence || wine_batch.state
    work_order.work_order_wine_batches.build(
      wine_batch_id: wine_batch.id,
      future_state: future_state,
      old_state: wine_batch.state
    )

    # Validate and save
    unless work_order.valid?
      return Assistant::ToolCallResult.error(
        tool_call,
        "Validation failed: #{work_order.errors.full_messages.join(', ')}"
      )
    end

    work_order.save!

    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order.id })
  end

  # Creates a measurement work order associated with a wine batch
  def create_measurement_work_order(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "title", "description", "target_date", "wine_batch_id", "required_measurements" ]
    )

    wine_batch = @team.wine_batches.find_by(id: args["wine_batch_id"])
    unless wine_batch
      return Assistant::ToolCallResult.error(
        tool_call,
        "Wine batch with ID #{args['wine_batch_id']} not found"
      )
    end

    work_order = @team.work_orders.create!(
      type: WorkOrders::MeasurementWorkOrder.name,
      title: args["title"],
      description: args["description"],
      target_date: parse_date(args["target_date"]),
      status: "pending",
      creator: current_user,
      workable: wine_batch,
      details: {
        required_measurements: args["required_measurements"]
      }
    )

    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order.id })
  end

  # Creates an additive work order associated with a wine batch
  def create_additive_work_order(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "title", "description", "target_date", "wine_batch_id", "additives" ]
    )

    wine_batch = @team.wine_batches.find_by(id: args["wine_batch_id"])
    unless wine_batch
      return Assistant::ToolCallResult.error(
        tool_call,
        "Wine batch with ID #{args['wine_batch_id']} not found"
      )
    end

    work_order = @team.work_orders.create!(
      type: WorkOrders::AdditiveWorkOrder.name,
      title: args["title"],
      description: args["description"],
      target_date: parse_date(args["target_date"]),
      status: "pending",
      creator: current_user,
      workable: wine_batch
    )

    # Create each additive as a child record
    args["additives"].each do |additive|
      work_order.additives.create!(
        additive_type: additive["additive_type"],
        additive_unit: additive["additive_unit"],
        additive_amount: additive["additive_amount"]
      )
    end

    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order.id })
  end

  # Creates an sensory evaluation work order associated with a wine batch
  def create_sensory_evaluation_work_order(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "title", "description", "target_date", "wine_batch_id" ]
    )

    wine_batch = @team.wine_batches.find_by(id: args["wine_batch_id"])
    unless wine_batch
      return Assistant::ToolCallResult.error(
        tool_call,
        "wine batch with ID #{args['wine_batch_id']} not found"
      )
    end

    work_order = @team.work_orders.create!(
      type: WorkOrders::SensoryEvaluationWorkOrder.name,
      title: args["title"],
      description: args["description"],
      target_date: parse_date(args["target_date"]),
      status: "pending",
      creator: current_user,
      workable: wine_batch,
      details: {
        taste: args["taste"],
        smell: args["smell"],
        touch: args["touch"],
        appearance: args["appearance"]
      }.compact
    )

    Assistant::ToolCallResult.success(tool_call, { message: "OK", id: work_order.id })
  end

  # Logs a measurement directly to the database
  def log_measurement(tool_call)
    args = tool_call.arguments
    validate_required_args!(
      args,
      [ "wine_batch_id", "measurement_type", "measurement_value" ]
    )

    wine_batch = @team.wine_batches.find_by(id: args["wine_batch_id"])
    unless wine_batch
      return Assistant::ToolCallResult.error(
        tool_call,
        "Wine batch with ID #{args['wine_batch_id']} not found"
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
      measurable: wine_batch,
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
      [ "wine_batch_id", "evaluations" ]
    )

    wine_batch = @team.wine_batches.find_by(id: args["wine_batch_id"])
    unless wine_batch
      return Assistant::ToolCallResult.error(
        tool_call,
        "Wine batch with ID #{args['wine_batch_id']} not found"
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
      evaluable: wine_batch,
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
