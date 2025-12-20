class TeamConfig < ApplicationRecord
  belongs_to :team

  DEFAULT_CHAT_PROMPT = File.read(Rails.root.join("config/prompts/wine_batch_assistant_sys_prompt.txt")).strip
  DEFAULT_VINEYARD_CHAT_PROMPT = File.read(Rails.root.join("config/prompts/vineyard_block_assistant_sys_prompt.txt")).strip
  DEFAULT_VESSEL_CHAT_PROMPT = File.read(Rails.root.join("config/prompts/vessel_assistant_sys_prompt.txt")).strip
  DEFAULT_ASSESSMENT_PROMPT = File.read(Rails.root.join("config/prompts/wine_batch_assessment_sys_prompt.txt")).strip
  DEFAULT_VINEYARD_ASSESSMENT_PROMPT = File.read(Rails.root.join("config/prompts/vineyard_block_assessment_sys_prompt.txt")).strip

  validates :timezone,
    presence: true,
    inclusion: { in: ActiveSupport::TimeZone.all.map(&:name) }


  ### Wine batch chat system prompt
  def wine_batch_chat_system_prompt
    wine_batch_chat_system_prompt_override.presence || DEFAULT_CHAT_PROMPT
  end

  ### Wine batch chat system prompt default
  def wine_batch_chat_system_prompt_default
    DEFAULT_CHAT_PROMPT
  end


  ### Wine batch chat system prompt
  def vineyard_block_chat_system_prompt
    vineyard_block_chat_system_prompt_override.presence || DEFAULT_VINEYARD_CHAT_PROMPT
  end

  ### vineyard batch chat system prompt default
  def vineyard_block_chat_system_prompt_default
    DEFAULT_VINEYARD_CHAT_PROMPT
  end

  ### Vessel chat system prompt
  def vessel_chat_system_prompt
    DEFAULT_VESSEL_CHAT_PROMPT
  end

  ### Vessel chat system prompt default
  def vessel_chat_system_prompt_default
    DEFAULT_VESSEL_CHAT_PROMPT
  end


  ### Wine batch assessment system prompt
  def wine_batch_assessment_system_prompt
    wine_batch_assessment_system_prompt_override.presence || DEFAULT_ASSESSMENT_PROMPT
  end

  ### Vineyard batch assessment system prompt
  def vineyard_block_assessment_system_prompt
    vineyard_block_assessment_system_prompt_override.presence || DEFAULT_VINEYARD_ASSESSMENT_PROMPT
  end


  ### Wine batch assessment system prompt default
  def wine_batch_assessment_system_prompt_default
       DEFAULT_ASSESSMENT_PROMPT
  end

  ### Vineyard batch assessment system prompt default
  def vineyard_block_assessment_system_prompt_default
    DEFAULT_VINEYARD_ASSESSMENT_PROMPT
  end
end
