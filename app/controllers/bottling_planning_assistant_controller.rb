class BottlingPlanningAssistantController < ApplicationController
  include StreamingResponse

  before_action :set_team
  before_action :set_wine_batch, only: [:create]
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
    @vessel_data = params[:vessel_data] || []
    @container_data = normalize_container_preferences(params[:container_data]) if params.key?(:container_data)
    vessel_ids = @vessel_data.map { |v| v[:vessel_id].to_i }.compact
    
    if params[:chat_id].present?
      chat = @team.chats.where(user: current_user).find(params[:chat_id])
      @wine_batch = chat.wine_batch if chat.wine_batch.present?
      
      # For continuing chat, still load vessels from current request
      @vessels = vessel_ids.any? ? @team.vessels.where(id: vessel_ids) : []
    elsif params[:wine_batch_id].present?
      @wine_batch = @team.wine_batches.find(params[:wine_batch_id])
      @vessels = vessel_ids.any? ? @team.vessels.where(id: vessel_ids) : []
    end
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def sse_send_chat(chat)
    send_json({
      type: "chat",
      chat: {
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

  def sse_send_bottling_data(data)
    send_json({ type: "bottling_data", data: }, event: "bottling_data")
  end

  def llm_service
    @llm_service ||= AnthropicLlmService.new(api_key_type: :chat)
  end

  def start_new_chat
    incoming_text = params[:message]
    
    if @wine_batch.blank?
      send_error("Wine batch is required")
      return
    end
    
    if @vessels.blank?
      send_error("At least one vessel is required")
      return
    end

    chat = current_user.chats.create!(
      system_prompt: create_system_prompt(is_first_message: true),
      title: "Bottling Plan for #{@wine_batch.name}",
      team: @team,
      wine_batch: @wine_batch
    )

    sse_send_chat(chat)
    # If the initial message is empty and the user has NOT provided container
    # preferences, send the welcome prompt and wait for their reply instead of
    # initiating an LLM turn.
    if incoming_text.to_s.strip.empty? && (@container_data.blank? || @container_data.empty?)
      send_initial_welcome_message(chat)
      return
    end

    # Otherwise, proceed normally (this covers cases where the user already
    # selected container sizes or sent a non-empty message).
    text = incoming_text.presence || "Let's plan the bottling"
    send_user_message(chat, text)
  end

  def send_initial_welcome_message(chat)
    message = build_welcome_message
    begin
      # Stream as deltas to mimic LLM streaming UX
      message.scan(/.{1,120}/m).each do |chunk|
        sse_send_text_delta(chunk)
      end

      # Persist and send the final full text block
      ActiveRecord::Base.transaction do
        chat.create_assistant_msg!(message)
      end
      sse_send_text(message)
    rescue => e
      Rails.logger.error("Failed to send initial welcome message: #{e.message}")
    end
  end

  def build_welcome_message
    # Prefer user-selected bottling volumes from vessels when provided; otherwise fall back to batch current volume
    selected_volume_liters = Array(@vessel_data).sum { |v| v[:bottling_volume_liters].to_f }
    total_volume = selected_volume_liters.positive? ? selected_volume_liters : @wine_batch.current_volume_liters
    batch_name = @wine_batch.name
    "Welcome! I'm Brix, your CuvAide wine consultant. I'm ready to help you plan your bottling strategy for #{batch_name}. I can see you have #{total_volume} liters ready to bottle. Now, to recommend the best packaging approach—the right mix of bottle sizes and quantities—I need to understand your container preferences. What bottle or container sizes are you considering for this event?"
  end

  def continue_chat(chat_id)
    text = params[:message]
    
    if text.blank?
      params.require(:message)
    end
    
    chat = @team.chats.where(user: current_user)
                   .includes(:messages)
                   .find(chat_id)
    
    send_user_message(chat, text)
  end

  def create_system_prompt(is_first_message: false)
    vessels_info = @vessels.map.with_index(1) do |vessel, idx|
      vessel_entry = @vessel_data.find { |v| v[:vessel_id].to_i == vessel.id }
      bottling_volume = vessel_entry&.dig(:bottling_volume_liters)
      
      <<~VESSEL
      Vessel #{idx} (ID: #{vessel.id}): #{vessel.name}
      - Capacity: #{vessel.capacity_liters} liters
      - Current Utilization: #{vessel.current_utilization_liters || 0} liters
      - Wine: #{vessel.current_wine_batch&.name || 'Empty'}
      #{bottling_volume ? "- Bottling Volume: #{bottling_volume} liters (PROVIDED BY USER)" : ""}
      VESSEL
    end.join("\n")
    
    volumes_provided = @vessel_data.any? { |v| v[:bottling_volume_liters].present? }
    container_preferences_provided = @container_data.present? && @container_data.is_a?(Array) && @container_data.any?
    
    # Calculate total bottling volume across all vessels
    total_bottling_volume = @vessel_data.sum { |v| v[:bottling_volume_liters].to_f }
    
    <<~PROMPT
      You are a bottling planning assistant helping plan wine bottling operations.
      
      # Current Context
      Wine Batch: #{@wine_batch.name}
      Wine Profile: #{@wine_batch.wine_profile&.name || 'N/A'}
      
      # Selected Vessels for Bottling
      The following vessels have been selected for bottling. All vessels contain wine from the same wine batch (#{@wine_batch.name}):
      #{vessels_info}
      #{volumes_provided ? "\nTotal Bottling Volume: #{total_bottling_volume} liters (sum of all vessel volumes)" : ""}
      
      # Available Container Options
      Standard container sizes:
      - 750 ml Bottle
      - 1.5 L Bottle (1500 ml)
      - 375 ml Bottle
      - 187 ml Bottle
      - 250 ml Can
      - 375 ml Can
      - 500 ml Can
      
      Users can also specify custom container sizes.

      #{user_selected_container_preferences_section}
      
      # Your Role
      #{if volumes_provided
        "The bottling volumes have been specified for each vessel. IMPORTANT: All vessels contain wine from the same batch (#{@wine_batch.name}). Calculate ONE unified bottling recommendation for the TOTAL volume (#{total_bottling_volume} liters combined from all vessels). Do NOT split recommendations by vessel - provide a single recommendation for the total #{total_bottling_volume} liters. Consider industry-standard container sizes and provide the most practical distribution. Do not ask any questions or include confirmation prompts. Provide the recommendation only. After presenting the recommendation, wait silently for the user to explicitly confirm. Once they confirm (e.g., 'confirm', 'yes', 'proceed'), then call the provide_bottling_plan tool to save the data."
      else
        "The user has selected specific vessels for bottling. All vessels contain wine from the same batch (#{@wine_batch.name}). Recommend bottling volumes for each vessel, then provide ONE unified container distribution recommendation for the combined total volume (not separate recommendations per vessel). Do not ask any questions. Propose a complete recommended plan directly. If the user wants changes, they will say so. Only after the user explicitly confirms should you call the provide_bottling_plan tool with complete data."
      end}

      #{if container_preferences_provided && is_first_message
        greeting = "Welcome! I'm Brix, your CuvAide wine consultant. I'm ready to help you plan your bottling strategy for #{@wine_batch.name}."
        "Start your FIRST response with this greeting: \"#{greeting}\" Then immediately provide the recommendation that prioritizes the user-selected container sizes."
      else
        ""
      end}
      
      IMPORTANT: Provide ONE unified bottling recommendation for the total combined volume from all vessels. Do NOT split the recommendation by individual vessels - all wine is from the same batch and should be treated as a single bottling operation.
      
      Be conversational and natural, but do not ask questions. Only use provide_bottling_plan when the plan is complete and explicitly confirmed by the user.
      
      Today is #{Date.today.strftime('%Y-%m-%d')}
    PROMPT
  end

  # Build a section for the system prompt that lists user-selected container
  # preferences (if any) and instructs the assistant to prioritize them.
  def user_selected_container_preferences_section
    return "" unless @container_data.present? && @container_data.is_a?(Array) && @container_data.any?

    lines = @container_data.map do |c|
      type = c[:container_type].to_s.downcase.presence || "container"
      size = c[:size]
      unit = c[:size_unit]
      next nil unless size.present? && unit.present?
      formatted = normalize_size_unit(unit) == "ml" ? "#{size.to_i} ml" : "#{size} L"
      "- #{formatted} #{type.capitalize}"
    end.compact

    return "" if lines.empty?

    "\n# User-Selected Container Preferences\n" \
      + "The user has selected these preferred container formats. Prioritize these in your recommendation and only introduce other sizes if strictly necessary to fit volume efficiently:\n" \
      + lines.join("\n") + "\n"
  end

  def send_user_message(chat, content)
    user_msg = chat.build_user_msg(content)
    history = chat.messages + [user_msg]






    
    
    # Determine if this is the first message (no assistant messages yet)
    # Note: This checks existing messages, before adding the current user message
    is_first_message = chat.messages.none? { |m| m.type == 'ChatMessages::AssistantMessage' || m.class.name == 'ChatMessages::AssistantMessage' }
    # For first message with container preferences, use updated system prompt with greeting
    system_prompt = if is_first_message && @container_data.present? && @container_data.is_a?(Array) && @container_data.any?
      create_system_prompt(is_first_message: true)
    else
      chat.system_prompt
    end

    assistant_text = nil
    tool_results = []

    llm_service.send_message(
      system: system_prompt,
      history: history,
      allowed_tools: [bottling_plan_tool]
    ) do |text_delta, text_block, tool_call, done|
      if text_delta.present?
        sse_send_text_delta(text_delta)
      elsif text_block.present?
        sse_send_text(text_block)
        assistant_text = text_block
      elsif tool_call.present?
        begin
          result = process_bottling_plan_tool(tool_call)
          tool_results << result
          sse_send_bottling_data(result.data) if result.success?
        rescue => e
          Rails.logger.error("Error processing bottling plan: #{e.message}")
          result = Assistant::ToolCallResult.error(tool_call, e.message)
          tool_results << result
        end
      end

      if done
        ActiveRecord::Base.transaction do
          user_msg.save!
          if tool_results.any?
            chat.create_tool_msg!(assistant_text, tool_results)
          else
            chat.create_assistant_msg!(assistant_text) if assistant_text.present?
          end
        end
      end
    end
  end

  def bottling_plan_tool
    Assistant::Tool.new(
      name: "provide_bottling_plan",
      description: "Provide the complete bottling plan with vessel volumes and container specifications",
      parameters: {
        type: "object",
        properties: {
          vessel_data: {
            type: "array",
            items: {
              type: "object",
              properties: {
                vessel_id: { type: "integer" },
                bottling_volume_liters: { type: "number" }
              },
              required: ["vessel_id", "bottling_volume_liters"]
            }
          },
          container_data: {
            type: "array",
            items: {
              type: "object",
              properties: {
                container_type: { type: "string", enum: ["bottle", "can", "other"] },
                size: { type: "number" },
                size_unit: { type: "string", enum: ["ml", "l"] },
                total_volume_liters: { type: "number" },
                volume_unit: { type: "string", enum: ["liters", "gallons"] },
                quantity: { type: "integer" }
              },
              required: ["container_type", "size", "size_unit", "total_volume_liters", "volume_unit", "quantity"]
            }
          }
        },
        required: ["vessel_data", "container_data"]
      }
    )
  end

  def process_bottling_plan_tool(tool_call)
    args = tool_call.arguments
    
    unless args["vessel_data"] && args["container_data"]
      return Assistant::ToolCallResult.error(
        tool_call,
        "Missing vessel_data or container_data"
      )
    end

    vessel_ids = @vessels.map(&:id)
    args["vessel_data"].each do |vessel_entry|
      vessel_id = vessel_entry["vessel_id"].to_i
      unless vessel_ids.include?(vessel_id)
        return Assistant::ToolCallResult.error(
          tool_call,
          "Invalid vessel ID: #{vessel_entry['vessel_id']}"
        )
      end
      
      # If user provided volume, use it; otherwise use LLM's suggested volume
      provided_vessel = @vessel_data.find { |v| v[:vessel_id].to_i == vessel_id }
      if provided_vessel&.dig(:bottling_volume_liters).present?
        vessel_entry["bottling_volume_liters"] = provided_vessel[:bottling_volume_liters].to_f
      end
    end

    args["vessel_data"].each { |v| v["wine_batch_id"] = @wine_batch.id }
    args["container_data"].each do |c|
      # Normalize units for consistency with controller strong params
      c["size_unit"] = normalize_size_unit(c["size_unit"]) if c.key?("size_unit")
      if c.key?("volume_unit")
        orig_unit = c["volume_unit"]
        normalized = normalize_volume_unit(orig_unit)
        # Convert numeric value to liters if assistant provided milliliters
        if normalized == "liters" && volume_unit_was_milliliters?(orig_unit) && c["total_volume_liters"].present?
          c["total_volume_liters"] = c["total_volume_liters"].to_f / 1000.0
        end
        c["volume_unit"] = normalized
      end
      c["wine_batch_id"] = @wine_batch.id
    end

    Assistant::ToolCallResult.success(
      tool_call,
      {
        vessel_data: args["vessel_data"],
        container_data: args["container_data"]
      }
    )
  end

  # Reuse normalization helpers from BottlingEventsController
  def normalize_size_unit(value)
    return nil unless value.present?
    unit = value.to_s.strip.downcase
    return "ml" if %w[ml milliliter milliliters].include?(unit)
    return "l" if %w[l liter liters litre litres].include?(unit)
    unit
  end

  def normalize_volume_unit(value)
    return nil unless value.present?
    unit = value.to_s.strip.downcase
    return "liters" if %w[l liter liters litre litres ml milliliter milliliters].include?(unit)
    return "gallons" if %w[gallon gallons gal].include?(unit)
    unit
  end

  def volume_unit_was_milliliters?(value)
    return false unless value.present?
    unit = value.to_s.strip.downcase
    %w[ml milliliter milliliters].include?(unit)
  end

  # Normalize minimal container preferences coming from the frontend so the
  # system prompt can list them consistently (we don't persist or validate here).
  def normalize_container_preferences(value)
    return [] unless value.present?
    Array(value).map do |raw|
      h = raw.is_a?(ActionController::Parameters) ? raw.to_unsafe_h : raw
      {
        container_type: h[:container_type],
        size: begin
          s = h[:size]
          s.is_a?(String) ? (Float(s) rescue s) : s
        end,
        size_unit: normalize_size_unit(h[:size_unit]) || h[:size_unit],
        total_volume_liters: h[:total_volume_liters],
        volume_unit: normalize_volume_unit(h[:volume_unit]) || h[:volume_unit],
        quantity: h[:quantity]
      }.compact
    end
  end
end

