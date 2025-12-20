class Chat < ApplicationRecord
  belongs_to :user
  belongs_to :team
  belongs_to :wine_batch, optional: true
  belongs_to :vineyard_block, optional: true
  belongs_to :vessel, optional: true
  belongs_to :blending_draft, optional: true

  has_many :messages,
    class_name: "ChatMessage",
    dependent: :destroy

  validates :system_prompt,
    presence: true

  validate :wine_batch_belongs_to_team, if: -> { wine_batch.present? }
  validate :vineyard_block_belongs_to_team, if: -> { vineyard_block.present? }
  validate :vessel_belongs_to_team, if: -> { vessel.present? }
  validate :blending_draft_belongs_to_team, if: -> { blending_draft.present? }
  validate :only_one_foreign_key_present

  def wine_batch_belongs_to_team
    errors.add(:wine_batch, "must belong to the same team") if wine_batch.team_id != team_id
  end

 def vineyard_block_belongs_to_team
    errors.add(:vineyard_block, "must belong to the same team") if vineyard_block.team_id != team_id
  end

  def vessel_belongs_to_team
    errors.add(:vessel, "must belong to the same team") if vessel.team_id != team_id
  end

  def blending_draft_belongs_to_team
    errors.add(:blending_draft, "must belong to the same team") if blending_draft.team_id != team_id
  end

 def only_one_foreign_key_present
    foreign_keys = [wine_batch_id, vineyard_block_id, vessel_id, blending_draft_id].compact
    if foreign_keys.count == 0
      errors.add(:base, "At least one of wine_batch_id, vineyard_block_id, vessel_id, or blending_draft_id must be present")
    elsif foreign_keys.count > 1
      errors.add(:base, "Only one of wine_batch_id, vineyard_block_id, vessel_id, or blending_draft_id can be present")
    end
  end

  def build_user_msg(content, image: nil, images: nil)
    if image.present?
      images = [image]
    end
    
    ChatMessages::UserMessage.new(
      chat: self,
      content: content,
      images: images
    )
  end

   def create_user_msg!(content, image: nil, images: nil)
    build_user_msg(content, image: image, images: images).tap(&:save!)
  end

  def build_assistant_msg(content)
    ChatMessages::AssistantMessage.new(
      chat: self,
      content:
    )
  end

  def create_assistant_msg!(content)
     build_assistant_msg(content).tap(&:save!)
  end

  def build_tool_msg(assistant_text, tool_call_results)
    ChatMessages::ToolUse.from_tool_call_results(
      self,
      assistant_text,
      tool_call_results
    )
  end

  def create_tool_msg!(assistant_text, tool_call_results)
    build_tool_msg(assistant_text, tool_call_results).save!
  end
end
