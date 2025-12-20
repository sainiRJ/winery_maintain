# frozen_string_literal: true

# Controller for the Blending Planning Assistant chat interface.

class BlendingPlanningAssistantController < ApplicationController
  include StreamingResponse

  before_action :set_team
  before_action :set_blending_draft, only: [:create] # Optional - only if chat_id is provided (for continuing chats)
  before_action :authorize_team_member
  before_action :extract_payload_data, only: [:create]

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

  def set_blending_draft
    # Optional - only fetch if continuing an existing chat that has a blending_draft
    if params[:chat_id].present?
      chat = @team.chats.where(user: current_user).find(params[:chat_id])
      @blending_draft = chat.blending_draft if chat.blending_draft.present?
    end
    # Note: blending_draft_id is no longer accepted as a parameter
    # Chats are created without blending_draft and work with payload data instead
  end

  def extract_payload_data
    # Extract blending data from payload and normalize to symbol keys
    raw_data = params[:blending_data] || {}
    # Convert ActionController::Parameters to hash if needed
    raw_data = raw_data.to_unsafe_h if raw_data.is_a?(ActionController::Parameters)
    @blending_data = normalize_hash_keys(raw_data)
    
    # If source_batches is an array of IDs, fetch the batch data from database
    if @blending_data[:source_batches].is_a?(Array) && @blending_data[:source_batches].any?
      first_item = @blending_data[:source_batches].first
      # Check if it's an array of IDs (integers) rather than objects
      if first_item.is_a?(Integer) || (first_item.is_a?(String) && first_item.match?(/^\d+$/))
        @blending_data[:source_batches] = fetch_source_batches_data(@blending_data[:source_batches])
      end
    end
    
    # Validate required payload fields
    if @blending_data.blank? && @blending_draft.blank?
      raise ArgumentError, "Either blending_data payload is required, or continue an existing chat with blending_draft"
    end
  end

  def fetch_source_batches_data(batch_ids)
    # Convert to integers and fetch batches from database
    batch_ids = batch_ids.map(&:to_i)
    batches = @team.wine_batches.where(id: batch_ids).includes(:current_vessels, :intake_event)
    
    # Validate all batches were found
    found_ids = batches.pluck(:id)
    missing_ids = batch_ids - found_ids
    if missing_ids.any?
      raise ArgumentError, "Wine batches not found or not accessible: #{missing_ids.join(', ')}"
    end
    
    # Transform to expected format
    batches.map do |batch|
      {
        id: batch.id,
        name: batch.name,
        current_volume_liters: batch.current_volume_liters || 0,
        state: batch.state,
        vintage_year: batch.intake_event&.vintage_year,
        vessels_count: batch.current_vessels.count
      }
    end
  end

  def normalize_hash_keys(hash)
    return {} if hash.blank?
    
    hash.each_with_object({}) do |(key, value), result|
      normalized_key = key.is_a?(String) ? key.to_sym : key
      
      if value.is_a?(Hash)
        result[normalized_key] = normalize_hash_keys(value)
      elsif value.is_a?(Array)
        result[normalized_key] = value.map { |item| item.is_a?(Hash) ? normalize_hash_keys(item) : item }
      else
        result[normalized_key] = value
      end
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
        blending_draft_id: chat.blending_draft_id
      }
    }, event: "chat")
  end

  def sse_send_text_delta(delta)
    send_json({ type: "text_delta", delta: }, event: "text_delta")
  end

  def sse_send_text(text)
    send_json({ type: "text", text: }, event: "text")
  end

  def sse_send_blending_data(data)
    send_json({ type: "blending_data", data: }, event: "blending_data")
  end

  def llm_service
    @llm_service ||= AnthropicLlmService.new(api_key_type: :chat)
  end

  def start_new_chat
    incoming_text = params[:message]

    blend_name = @blending_data[:new_blend_name] || @blending_draft&.new_blend_name || 'New Blend'

    # Get first wine batch ID from source batches for foreign key
    # Try from payload data first, then from blending_draft
    data = @blending_data.presence || extract_data_from_draft
    first_wine_batch_id = data[:source_batches]&.first&.dig(:id)

    chat = current_user.chats.create!(
      system_prompt: create_system_prompt(is_first_message: true),
      title: "Blending Plan for #{blend_name}",
      team: @team,
      wine_batch_id: first_wine_batch_id
    )

    sse_send_chat(chat)

    text = incoming_text.presence || "Help me plan the blending volumes"
    send_user_message(chat, text)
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
    # Use payload data if available, otherwise fall back to blending_draft
    data = @blending_data.presence || extract_data_from_draft

    source_batches_info = build_source_batches_info(data[:source_batches])

    trial_options_info = build_trial_options_info(data[:selected_trial_option])

    # Target volume is recommended by LLM, not from payload
    # Only show it if it was previously set via tool (stored in blending_draft)
    target_volume_info = if @blending_draft&.target_volume_liters.present?
      "Current Target Volume: #{@blending_draft.target_volume_liters.to_f.round(2)} liters"
    else
      "Target Volume: Not set yet - you should recommend an appropriate target volume based on available volumes and blend percentages"
    end

    max_blend_info = begin
      max_amount = calculate_max_blend_amount(data[:source_batches], data[:selected_trial_option])
      "Maximum Blend Amount: #{max_amount.round(2)} liters"
    rescue => e
      Rails.logger.error("Error calculating max blend amount: #{e.message}")
      "Maximum Blend Amount: Calculating..."
    end

    blend_date_str = if data[:blend_date_time].present?
      DateTime.parse(data[:blend_date_time].to_s).strftime('%Y-%m-%d %H:%M')
    else
      'Not set'
    end

    <<~PROMPT
      You are a blending planning assistant helping plan wine blending operations.

      # Current Context
      Blend Name: #{data[:new_blend_name] || 'Not set'}
      Blend Vintage: #{data[:new_blend_vintage] || 'Not set'}
      Wine Profile: #{data[:wine_profile_name] || 'Not set'}
      Blend Date: #{blend_date_str}
      Current Step: #{data[:current_step] || 1} of 4

      # Source Batches
      #{source_batches_info}

      # Selected Trial Option
      #{trial_options_info}

      # Target Volume
      #{target_volume_info}
      #{max_blend_info}

      # Your Role
      Help the user determine the appropriate target volume for the blend and assist with data entry for blend amounts in source and destination vessels.

      You should:
      1. Analyze the available volumes and selected trial option percentages to recommend an appropriate target volume
      2. Proactively suggest a target volume based on the maximum blend amount calculation
      3. Use the set_target_volume tool to set the recommended target volume
      4. Auto-populate blend amounts for source vessels using the set_source_vessel_blend_amounts tool
      5. Auto-populate blend amounts for destination vessels using the set_destination_vessel_blend_amounts tool

      Be conversational and helpful. You should proactively recommend a target volume based on the available data. When the user confirms a target volume or asks you to set it, use the set_target_volume tool. When they ask you to calculate or set vessel amounts, use the appropriate tool.

      Today is #{Date.today.strftime('%Y-%m-%d')}
    PROMPT
  end

  def extract_data_from_draft
    return {} unless @blending_draft

    draft = @blending_draft
    selected_option = draft.selected_trial_option

    {
      new_blend_name: draft.new_blend_name,
      new_blend_vintage: draft.new_blend_vintage,
      wine_profile_name: draft.wine_profile&.name,
      blend_date_time: draft.blend_date_time,
      current_step: draft.current_step,
      target_volume_liters: draft.target_volume_liters,
      source_batches: draft.source_wine_batches.includes(:current_vessels).map do |batch|
        {
          id: batch.id,
          name: batch.name,
          current_volume_liters: batch.current_volume_liters || 0,
          state: batch.state,
          vintage_year: batch.intake_event&.vintage_year,
          vessels_count: batch.current_vessels.count
        }
      end,
      selected_trial_option: selected_option ? {
        option_number: selected_option.option_number,
        trial_percentages: selected_option.trial_percentages.includes(:wine_batch).map do |tp|
          {
            percentage: tp.percentage,
            wine_batch_id: tp.wine_batch_id,
            wine_batch_name: tp.wine_batch.name
          }
        end
      } : nil
    }
  end

  def build_source_batches_info(source_batches)
    return "No source batches provided" if source_batches.blank?

    source_batches.map.with_index(1) do |batch, idx|
      available_volume = (batch[:current_volume_liters] || 0).to_f
      vessels_count = (batch[:vessels_count] || 0).to_i
      <<~BATCH
      Source Batch #{idx}: #{batch[:name]}
      - Available Volume: #{available_volume.round(2)} liters
      - Status: #{batch[:state] || 'N/A'}
      - Year: #{batch[:vintage_year] || 'N/A'}
      - Number of Vessels: #{vessels_count}
      BATCH
    end.join("\n")
  end

  def build_trial_options_info(selected_option)
    return "No trial option selected yet. Please select a trial option first." if selected_option.blank?

    option_number = selected_option[:option_number]
    percentages = (selected_option[:trial_percentages] || []).map do |tp|
      "#{tp[:percentage]}% #{tp[:wine_batch_name]}"
    end.join(", ")

    "Selected Option #{option_number}: #{percentages}"
  end

  def calculate_max_blend_amount(source_batches, selected_option)
    return 0 if source_batches.blank? || selected_option.blank?

    trial_percentages = selected_option[:trial_percentages] || []
    return 0 if trial_percentages.empty?

    # Create a lookup for batch volumes
    batch_volumes = {}
    source_batches.each do |batch|
      batch_id = batch[:id].to_i
      batch_volumes[batch_id] = (batch[:current_volume_liters] || 0).to_f
    end

    max_amounts = trial_percentages.map do |tp|
      batch_id = tp[:wine_batch_id].to_i
      available_volume = batch_volumes[batch_id] || 0
      percentage = tp[:percentage].to_f
      next 0 if percentage.zero?
      available_volume / (percentage / 100.0)
    end.compact

    max_amounts.min || 0
  end

  def send_user_message(chat, content)
    user_msg = chat.build_user_msg(content)
    history = chat.messages + [user_msg]

    is_first_message = chat.messages.none? { |m| m.type == 'ChatMessages::AssistantMessage' || m.class.name == 'ChatMessages::AssistantMessage' }
    system_prompt = if is_first_message
      create_system_prompt(is_first_message: true)
    else
      chat.system_prompt
    end

    assistant_text = nil
    tool_results = []

    llm_service.send_message(
      system: system_prompt,
      history: history,
      allowed_tools: [set_target_volume_tool, set_source_vessel_blend_amounts_tool, set_destination_vessel_blend_amounts_tool]
    ) do |text_delta, text_block, tool_call, done|
      if text_delta.present?
        sse_send_text_delta(text_delta)
      elsif text_block.present?
        sse_send_text(text_block)
        assistant_text = text_block
      elsif tool_call.present?
        begin
          result = process_tool_call(tool_call)
          tool_results << result
          sse_send_blending_data(result.data) if result.success?
        rescue => e
          Rails.logger.error("Error processing tool call: #{e.message}")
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

  def set_target_volume_tool
    Assistant::Tool.new(
      name: "set_target_volume",
      description: "Set the target volume for the blend in liters",
      parameters: {
        type: "object",
        properties: {
          volume_liters: {
            type: "number",
            description: "Target volume in liters"
          }
        },
        required: ["volume_liters"]
      }
    )
  end

  def set_source_vessel_blend_amounts_tool
    Assistant::Tool.new(
      name: "set_source_vessel_blend_amounts",
      description: "Set blend amounts for source vessels",
      parameters: {
        type: "object",
        properties: {
          vessels: {
            type: "array",
            items: {
              type: "object",
              properties: {
                vessel_id: { type: "integer" },
                blend_amount_liters: { type: "number" }
              },
              required: ["vessel_id", "blend_amount_liters"]
            }
          }
        },
        required: ["vessels"]
      }
    )
  end

  def set_destination_vessel_blend_amounts_tool
    Assistant::Tool.new(
      name: "set_destination_vessel_blend_amounts",
      description: "Set blend amounts for destination vessels",
      parameters: {
        type: "object",
        properties: {
          vessels: {
            type: "array",
            items: {
              type: "object",
              properties: {
                vessel_id: { type: "integer" },
                blend_amount_liters: { type: "number" }
              },
              required: ["vessel_id", "blend_amount_liters"]
            }
          }
        },
        required: ["vessels"]
      }
    )
  end

  def process_tool_call(tool_call)
    case tool_call.name
    when "set_target_volume"
      process_set_target_volume(tool_call)
    when "set_source_vessel_blend_amounts"
      process_set_source_vessel_blend_amounts(tool_call)
    when "set_destination_vessel_blend_amounts"
      process_set_destination_vessel_blend_amounts(tool_call)
    else
      Assistant::ToolCallResult.error(tool_call, "Unknown tool: #{tool_call.name}")
    end
  end

  def process_set_target_volume(tool_call)
    args = tool_call.arguments
    volume_liters = args["volume_liters"].to_f

    unless volume_liters > 0
      return Assistant::ToolCallResult.error(tool_call, "Volume must be greater than 0")
    end

    # Validate against max blend amount
    data = @blending_data.presence || extract_data_from_draft
    max_amount = calculate_max_blend_amount(data[:source_batches], data[:selected_trial_option])
    
    if volume_liters > max_amount
      return Assistant::ToolCallResult.error(
        tool_call,
        "Target volume (#{volume_liters}L) exceeds maximum blend amount (#{max_amount.round(2)}L)"
      )
    end

    # Update blending_draft if it exists, otherwise just return the data
    if @blending_draft
      @blending_draft.update!(target_volume_liters: volume_liters)
    end

    Assistant::ToolCallResult.success(
      tool_call,
      {
        target_volume_liters: volume_liters,
        message: "Target volume set to #{volume_liters.round(2)} liters"
      }
    )
  end

  def process_set_source_vessel_blend_amounts(tool_call)
    args = tool_call.arguments
    vessels_data = args["vessels"] || []

    unless vessels_data.is_a?(Array) && vessels_data.any?
      return Assistant::ToolCallResult.error(tool_call, "Vessels array is required")
    end

    # Validate vessel IDs belong to team
    vessel_ids = vessels_data.map { |v| v["vessel_id"].to_i }
    valid_vessels = @team.vessels.where(id: vessel_ids)
    if valid_vessels.count != vessel_ids.count
      return Assistant::ToolCallResult.error(tool_call, "One or more vessel IDs are invalid")
    end

    # Update or create source vessel records if blending_draft exists
    if @blending_draft
      vessels_data.each do |vessel_data|
        vessel_id = vessel_data["vessel_id"].to_i
        blend_amount = vessel_data["blend_amount_liters"].to_f

        source_vessel = @blending_draft.source_vessels.find_by(vessel_id: vessel_id)
        if source_vessel
          source_vessel.update!(blend_amount_liters: blend_amount)
        else
          @blending_draft.source_vessels.create!(
            vessel_id: vessel_id,
            blend_amount_liters: blend_amount
          )
        end
      end
    end

    Assistant::ToolCallResult.success(
      tool_call,
      {
        source_vessels: vessels_data,
        message: "Source vessel blend amounts updated"
      }
    )
  end

  def process_set_destination_vessel_blend_amounts(tool_call)
    args = tool_call.arguments
    vessels_data = args["vessels"] || []

    unless vessels_data.is_a?(Array) && vessels_data.any?
      return Assistant::ToolCallResult.error(tool_call, "Vessels array is required")
    end

    # Validate vessel IDs belong to team
    vessel_ids = vessels_data.map { |v| v["vessel_id"].to_i }
    valid_vessels = @team.vessels.where(id: vessel_ids)
    if valid_vessels.count != vessel_ids.count
      return Assistant::ToolCallResult.error(tool_call, "One or more vessel IDs are invalid")
    end

    # Update or create destination vessel records if blending_draft exists
    if @blending_draft
      vessels_data.each do |vessel_data|
        vessel_id = vessel_data["vessel_id"].to_i
        blend_amount = vessel_data["blend_amount_liters"].to_f

        dest_vessel = @blending_draft.destination_vessels.find_by(vessel_id: vessel_id)
        if dest_vessel
          dest_vessel.update!(blend_amount_liters: blend_amount)
        else
          @blending_draft.destination_vessels.create!(
            vessel_id: vessel_id,
            blend_amount_liters: blend_amount
          )
        end
      end
    end

    Assistant::ToolCallResult.success(
      tool_call,
      {
        destination_vessels: vessels_data,
        message: "Destination vessel blend amounts updated"
      }
    )
  end
end



