class ChatsController < ApplicationController
  before_action :set_team
  before_action :authorize_team_member

  def index
    scope = @team.chats.where(user: current_user)
      .includes(:wine_batch, :vessel, :vineyard_block)
    scope = apply_sort(scope)
    @chats = paginate(scope)

    render :index
  end

  def show
    @chat = @team.chats.where(user: current_user).includes(:messages).find(params[:id])
    render :show
  end

  def create
    chat_params = chat_create_params
    
    # Validate that only one entity type is present
    if multiple_entities_present?(chat_params)
      render json: { errors: ["Only one entity type allowed"] }, status: :unprocessable_entity
      return
    end
    
    # Generate system prompt based on entity type
    system_prompt = generate_system_prompt(chat_params)
    
    # Generate title
    title = generate_title(chat_params)
    
    chat_attributes = {
      system_prompt: system_prompt,
      title: title,
      team: @team,
      user: current_user
    }
    
    # Add entity association if present
    if chat_params[:wine_batch_id].present?
      chat_attributes[:wine_batch_id] = chat_params[:wine_batch_id]
    elsif chat_params[:vineyard_block_id].present?
      chat_attributes[:vineyard_block_id] = chat_params[:vineyard_block_id]
    elsif chat_params[:vessel_id].present?
      chat_attributes[:vessel_id] = chat_params[:vessel_id]
    end
    
    chat = current_user.chats.create!(chat_attributes)
    
    render json: {
      id: chat.id,
      team_id: chat.team_id,
      user_id: chat.user_id,
      wine_batch_id: chat.wine_batch_id,
      vineyard_block_id: chat.vineyard_block_id,
      vessel_id: chat.vessel_id,
      title: chat.title,
      created_at: chat.created_at,
      updated_at: chat.updated_at
    }, status: :created
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def destroy
    chat = @team.chats.where(user: current_user).find(params[:id])
    chat.destroy
    head :no_content
  end

  def save_messages
    chat = @team.chats.where(user: current_user).find(params[:id])
    
    message_params = params.require(:messages).permit(
      user_message: [:content, :role],
      assistant_message: [:content, :role],
      tool_messages: []
    )
    
    begin
      ActiveRecord::Base.transaction do
        # Save user message
        if message_params[:user_message].present?
          chat.create_user_msg!(
            message_params[:user_message][:content] || ""
          )
        end
        
        # Save assistant message
        if message_params[:assistant_message].present?
          chat.create_assistant_msg!(
            message_params[:assistant_message][:content] || ""
          )
        end
        
        # Save tool messages if present
        if message_params[:tool_messages].present?
          message_params[:tool_messages].each do |tool_msg|
            # Tool messages format: [assistant_text, tool_call_results]
            assistant_text = tool_msg["assistant_text"]
            tool_results = tool_msg["tool_results"] || []
            
            # For now, we'll create a basic tool message
            # This may need refinement based on actual tool message structure
            chat.messages.create!(
              type: "ChatMessages::ToolUse",
              content: assistant_text
            )
          end
        end
      end
      
      render json: { success: true }, status: :ok
    rescue => e
      render json: { errors: [e.message] }, status: :unprocessable_entity
    end
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def chat_create_params
    params.require(:chat).permit(:wine_batch_id, :vineyard_block_id, :vessel_id)
  end

  def multiple_entities_present?(params)
    [params[:wine_batch_id], params[:vineyard_block_id], params[:vessel_id]].compact.size > 1
  end

  def generate_system_prompt(chat_params)
    # This is a placeholder - Python will handle AI processing
    # Rails just needs to store a minimal prompt for the Chat record
    # In production, this could generate a full prompt like Rails does today
    "You are Brix, a knowledgeable winemaking assistant. Today is #{Date.today.strftime('%Y-%m-%d')}"
  end

  def generate_title(chat_params)
    if chat_params[:wine_batch_id].present?
      wine_batch = @team.wine_batches.find(chat_params[:wine_batch_id])
      "Chat with Brix about #{wine_batch.name} on #{Time.current.strftime("%B %Y")}"
    elsif chat_params[:vineyard_block_id].present?
      vineyard_block = @team.vineyard_blocks.find(chat_params[:vineyard_block_id])
      "Chat with Brix about #{vineyard_block.name} on #{Time.current.strftime("%B %Y")}"
    elsif chat_params[:vessel_id].present?
      vessel = @team.vessels.find(chat_params[:vessel_id])
      "Chat with Brix about #{vessel.name} on #{Time.current.strftime("%B %Y")}"
    else
      "Chat with Brix on #{Time.current.strftime("%B %Y")}"
    end
  end
end
