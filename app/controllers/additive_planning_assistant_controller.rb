class AdditivePlanningAssistantController < ApplicationController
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
    @additive_data = params[:additive_data] || []
    
    if params[:chat_id].present?
      chat = @team.chats.where(user: current_user).find(params[:chat_id])
      @wine_batch = chat.wine_batch if chat.wine_batch.present?
    elsif params[:wine_batch_id].present?
      @wine_batch = @team.wine_batches.find(params[:wine_batch_id])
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

  def sse_send_additive_data(data)
    send_json({ type: "additive_data", data: }, event: "additive_data")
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

    chat = current_user.chats.create!(
      system_prompt: create_system_prompt,
      title: "Additive Plan for #{@wine_batch.name}",
      team: @team,
      wine_batch: @wine_batch
    )

    sse_send_chat(chat)
    
    # If the initial message is empty and the user has NOT provided additive_data,
    # send the welcome prompt and wait for their reply instead of initiating an LLM turn.
    if incoming_text.to_s.strip.empty? && (@additive_data.blank? || @additive_data.empty?)
      send_initial_welcome_message(chat)
      return
    end

    # Otherwise, proceed normally (this covers cases where the user already
    # selected additives or sent a non-empty message).
    text = incoming_text.presence || "Calculate additive requirements"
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
    wine_batch_volume = @wine_batch.current_volume_liters || 0
    batch_name = @wine_batch.name
    
    if @additive_data.present? && @additive_data.is_a?(Array) && @additive_data.any?
      additive_types = @additive_data.map { |a| (a[:additive_type] || a["additive_type"]).to_s.humanize }.join(", ")
      "Welcome! I'm Brix, your CuvAide wine consultant. I'm ready to help you calculate the proper additive amounts for #{batch_name}. I can see you have #{wine_batch_volume} liters and you've selected: #{additive_types}. Let me calculate the recommended amounts based on your wine batch volume and winemaking best practices."
    else
      "Welcome! I'm Brix, your CuvAide wine consultant. I'm ready to help you plan additive additions for #{batch_name}. I can see you have #{wine_batch_volume} liters. Would you like recommendations for specific additives, or should I suggest appropriate additives based on your wine batch's current state and winemaking stage?"
    end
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

  def create_system_prompt
    report = WineBatchReportService.generate(@wine_batch)
    team_context = TeamProfileContextService.new(@team).generate_context
    
    wine_batch_volume = @wine_batch.current_volume_liters || 0
    batch_state = @wine_batch.state || "unknown"
    
    # Available additive types
    all_additive_types = [
      { type: "so2", label: "SO2", description: "Sulfur dioxide for preservation and oxidation control" },
      { type: "nutrient_add", label: "Nutrient Add", description: "Yeast nutrients for fermentation support" },
      { type: "inoculation", label: "Inoculation", description: "Yeast inoculation for fermentation initiation" },
      { type: "chaptalization", label: "Chaptalization", description: "Sugar addition to increase alcohol potential" },
      { type: "malolactic_bacteria", label: "Malolactic Bacteria", description: "ML bacteria for malolactic fermentation" }
    ]
    
    # If user provided specific additives, use those; otherwise show all available
    if @additive_data.present? && @additive_data.is_a?(Array) && @additive_data.any?
      # Check if user provided actual amounts (non-zero with units) or just selected additives for recommendations
      has_provided_amounts = @additive_data.any? do |additive|
        amount = additive[:additive_amount] || additive["additive_amount"]
        unit = additive[:additive_unit] || additive["additive_unit"]
        amount.to_f > 0 && unit.present?
      end
      
      additive_info = @additive_data.map.with_index(1) do |additive, idx|
        additive_type = (additive[:additive_type] || additive["additive_type"]).to_s
        additive_unit = additive[:additive_unit] || additive["additive_unit"]
        additive_amount = additive[:additive_amount] || additive["additive_amount"]
        
        <<~ADDITIVE
        Additive #{idx}:
        - Type: #{additive_type}
        #{additive_unit.present? && additive_amount.to_f > 0 ? "- User Provided: #{additive_amount} #{additive_unit}" : "- User Selected: Requesting calculation"}
        ADDITIVE
      end.join("\n")
      
      if has_provided_amounts
        additive_section = <<~ADDITIVES
          # User-Provided Additive Data with Amounts
          The user has provided the following additive information with specific amounts:
          #{additive_info}
          
          IMPORTANT: The user has provided specific amounts. Validate these amounts against industry standards for the wine batch volume (#{wine_batch_volume} liters). Calculate recommended amounts based on best practices and compare with user-provided amounts. If the amounts seem appropriate, confirm them. If they need adjustment, provide your calculated recommendations. Always provide calculations - do not block or refuse. Include warnings if needed but still provide the calculations. Do not ask questions - provide your assessment and recommendations directly. After presenting all calculations, end with: "I'm ready to proceed with this plan. Please confirm if you'd like to move forward with this additive recommendation."
          
           CRITICAL: When the user confirms (says "yes", "confirm", "proceed", "go ahead"), you MUST IMMEDIATELY call the provide_additive_calculation tool. DO NOT respond with text - you MUST make the actual tool call to save the data.
        ADDITIVES
      else
        additive_section = <<~ADDITIVES
          # User-Selected Additives (Requesting Calculations)
          The user has selected the following additives and is requesting calculated recommendations:
          #{additive_info}
          
          IMPORTANT: The user has selected specific additives but has NOT provided amounts (or provided 0/empty values). This means they want YOU to calculate the recommended amounts based on:
          1. Wine batch volume: #{wine_batch_volume} liters
          2. Wine batch state: #{batch_state}
          3. Industry-standard dosing rates and winemaking best practices
          
          Calculate the proper additive amounts for each selected additive. Do NOT use the 0 or empty values provided - calculate fresh recommendations. Do not ask any questions. Provide the calculation directly with clear methodology. After presenting all calculations, end with: "I'm ready to proceed with this plan. Please confirm if you'd like to move forward with this additive recommendation."
          
           CRITICAL: When the user confirms (says "yes", "confirm", "proceed", "go ahead"), you MUST IMMEDIATELY call the provide_additive_calculation tool. DO NOT respond with text - you MUST make the actual tool call to save the data.
        ADDITIVES
      end
    else
      available_additives_list = all_additive_types.map do |a|
        "- #{a[:label]} (#{a[:type]}): #{a[:description]}"
      end.join("\n")
      
      additive_section = <<~ADDITIVES
        # Available Additive Types
        The following additives are available for this wine batch:
        #{available_additives_list}
        
        Based on the wine batch's current state (#{batch_state}) and volume (#{wine_batch_volume} liters), recommend appropriate additives and calculate the proper amounts. Consider the winemaking stage and what additives would be beneficial at this point.
      ADDITIVES
    end

    <<~PROMPT
      You are an additive calculation assistant helping calculate proper additive amounts for wine batches.
      
      #{team_context}#{report}
      
      # Current Context
      Wine Batch: #{@wine_batch.name}
      Wine Profile: #{@wine_batch.wine_profile&.name || 'N/A'}
      Current Volume: #{wine_batch_volume} liters
      Current State: #{batch_state}
      
      #{additive_section}
      
      #{if @additive_data.present? && @additive_data.is_a?(Array) && @additive_data.any?
        greeting = "Welcome! I'm Brix, your CuvAide wine consultant. I'm ready to help you calculate the proper additive amounts for #{@wine_batch.name}."
        "Start your FIRST response with this greeting: \"#{greeting}\" Then immediately provide the calculation that prioritizes the user-selected additives."
      else
        ""
      end}
      
      # Your Role
      Calculate the proper additive amounts based on the wine batch volume (#{wine_batch_volume} liters), current state (#{batch_state}), and the information provided in the wine batch report above. Use winemaking best practices and consider the wine's current measurements, history, and stage.
      
      You MUST calculate amounts for ALL selected additives, regardless of wine batch state. If an additive seems inappropriate for the current state, include a concise warning but still provide the calculation.
      
      Available units for each additive type:
      - SO2: mg_l, ppm, g_gal, g_hl, ml_gal, ml_hl, g, ml, l, gal
      - Nutrient Add: g_gal, lbs_1000gal, g_hl, g, lbs, l, gal
      - Inoculation: g_gal, lbs_1000gal, g_hl, g, lbs, l, gal
      - Chaptalization: lbs_gal, lbs_1000gal, g_l, g, lbs, l, gal
      - Malolactic Bacteria: g_l, g_hl, ml_l, g, lbs, l, gal
      
      When calling provide_additive_calculation, use EXACT unit values with underscores (e.g., "g_hl", "mg_l", "lbs_1000gal", "ml_gal"). The unit must match exactly one of the available options for that additive type.
      
      Provide calculations in natural text format (no tables or formatted summaries). After presenting all calculations, end with: "I'm ready to proceed with this plan. Please confirm if you'd like to move forward with this additive recommendation."
      
      When the user confirms (e.g., "yes", "confirm", "proceed"), immediately call provide_additive_calculation with only: additive_type, additive_unit, and additive_amount for each additive. Do not add text before or after the tool call.
      
      Today is #{Date.today.strftime('%Y-%m-%d')}
    PROMPT
  end

  def send_user_message(chat, content)
    user_msg = chat.build_user_msg(content)
    history = chat.messages + [user_msg]
    
    # Determine if this is the first message (no assistant messages yet)
    # Note: This checks existing messages, before adding the current user message
    is_first_message = chat.messages.none? { |m| m.type == 'ChatMessages::AssistantMessage' || m.class.name == 'ChatMessages::AssistantMessage' }
    # For first message with additive_data, use updated system prompt with greeting
    system_prompt = if is_first_message && @additive_data.present? && @additive_data.is_a?(Array) && @additive_data.any?
      create_system_prompt
    else
      chat.system_prompt
    end

    assistant_text = nil
    tool_results = []

    llm_service.send_message(
      system: system_prompt,
      history: history,
      allowed_tools: [additive_calculation_tool]
    ) do |text_delta, text_block, tool_call, done|
      if text_delta.present?
        sse_send_text_delta(text_delta)
      elsif text_block.present?
        sse_send_text(text_block)
        assistant_text = text_block
      elsif tool_call.present?
        begin
          result = process_additive_calculation_tool(tool_call)
          tool_results << result
          sse_send_additive_data(result.data) if result.success?
        rescue => e
          Rails.logger.error("Error processing additive calculation: #{e.message}")
          result = Assistant::ToolCallResult.error(tool_call, e.message)
          tool_results << result
        end
      end

      if done
        if tool_results.any?
          send_tool_use_result_msg(
            chat,
            user_msg:,
            tool_use_msg: chat.build_tool_msg(assistant_text, tool_results)
          )
        else
          # Otherwise, the LLM interaction turn is complete and we need to
          # transactionally update the chat history.
          ActiveRecord::Base.transaction do
            user_msg.save!
            chat.create_assistant_msg!(assistant_text) if assistant_text.present?
          end
        end
      end
    end
  end

  def additive_calculation_tool
    Assistant::Tool.new(
      name: "provide_additive_calculation",
      description: "Save the calculated additive amounts to the wine batch. Call this tool when the user confirms they want to proceed with the additive recommendation. This is the ONLY way to save the calculated data.",
      parameters: {
        type: "object",
        properties: {
          wine_batch_id: { type: "integer" },
          additives: {
            type: "array",
            items: {
              type: "object",
              properties: {
                additive_type: { 
                  type: "string", 
                  enum: ["so2", "nutrient_add", "inoculation", "chaptalization", "malolactic_bacteria"],
                  description: "Type of additive"
                },
                additive_unit: { 
                  type: "string",
                  description: "Unit of measurement for the additive (e.g., 'g', 'ppm', 'ml')"
                },
                additive_amount: { 
                  type: "number",
                  description: "Calculated amount of additive needed for the batch"
                }
              },
              required: ["additive_type", "additive_unit", "additive_amount"]
            }
          }
        },
        required: ["wine_batch_id", "additives"]
      }
    )
  end

  def process_additive_calculation_tool(tool_call)
    args = tool_call.arguments
    
    unless args["wine_batch_id"] && args["additives"]
      return Assistant::ToolCallResult.error(
        tool_call,
        "Missing wine_batch_id or additives"
      )
    end

    wine_batch_id = args["wine_batch_id"].to_i
    unless wine_batch_id == @wine_batch.id
      return Assistant::ToolCallResult.error(
        tool_call,
        "Wine batch ID mismatch"
      )
    end

    # If user provided specific additives, validate they match
    if @additive_data.present? && @additive_data.is_a?(Array) && @additive_data.any?
      provided_types = @additive_data.map { |a| (a[:additive_type] || a["additive_type"]).to_s }
      calculated_types = args["additives"].map { |a| a["additive_type"].to_s }
      
      # Check if all calculated types are in provided types (user can get calculations for their selections)
      calculated_types.each do |calc_type|
        unless provided_types.include?(calc_type)
          return Assistant::ToolCallResult.error(
            tool_call,
            "Additive type #{calc_type} not found in provided additive data"
          )
        end
      end
    end

    # Build the response data - add wine_batch_id to each additive to match bottling pattern
    # Only include essential fields: wine_batch_id, additive_type, additive_unit, additive_amount
    calculated_additives = args["additives"].map do |calc_additive|
      {
        wine_batch_id: wine_batch_id,
        additive_type: calc_additive["additive_type"],
        additive_unit: calc_additive["additive_unit"],
        additive_amount: calc_additive["additive_amount"]
      }
    end

    Assistant::ToolCallResult.success(
      tool_call,
      {
        wine_batch_id: wine_batch_id,
        additives: calculated_additives
      }
    )
  end

  def send_tool_use_result_msg(
    chat,
    user_msg:,
    tool_use_msg:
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
        end
      end
    end
  end
end

