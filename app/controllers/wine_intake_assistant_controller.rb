class WineIntakeAssistantController < ApplicationController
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

  def sse_send_text_delta(delta)
    send_json({ type: "text_delta", delta: }, event: "text_delta")
  end

  def sse_send_text(text)
    send_json({ type: "text", text: }, event: "text")
  end


  # MARK: LLM helpers

  def llm_service
    @llm_service ||= AnthropicLlmService.new
  end

  def start_new_chat
    send_user_message_to_llm
  end

  def continue_chat(chat_id)
    # For wine intake, we don't use chat records, so treat this as a new chat
    send_user_message_to_llm
  end

  def send_user_message_to_llm
    text = params.require(:message)
    
    # Extract user's intake data from params
    intake_data = extract_intake_data_from_params
    
    system_prompt = build_system_prompt_with_team_data(intake_data)
    user_message = ChatMessages::UserMessage.build(content: text)
    
    llm_service.send_message(
      system: system_prompt,
      history: [user_message],
      allowed_tools: []
    ) do |text_delta, text_block, tool_call, done|
      if text_delta.present?
        sse_send_text_delta(text_delta)
      elsif text_block.present?
        sse_send_text(text_block)
      end
    end
  end

  def extract_intake_data_from_params
    {
      batch_name: params[:batch_name],
      vintage_year: params[:vintage_year],
      total_grape_quantity: params[:total_grape_quantity],
      intake_at: params[:intake_at],
      state: params[:state],
      total_juice_quantity: params[:total_juice_quantity],
      pressed_juice_quantity: params[:pressed_juice_quantity],
      free_run_juice_quantity: params[:free_run_juice_quantity],
      vineyard_blocks: params[:vineyard_blocks], # This will include vineyard_block_id
      wine_profile_id: params[:wine_profile_id]
    }.compact
  end

  def build_system_prompt_with_team_data(intake_data = nil)
    base_prompt = File.read(Rails.root.join('config', 'prompts', 'wine_intake_assistant_sys_prompt.txt'))
    team_data = WineIntakeReportService.generate(@team, intake_data)
    base_prompt + "\n\n" + team_data
  end

end
