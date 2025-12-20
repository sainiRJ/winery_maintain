# The VineyardBlock model represents a distinct section of vineyard that produces grapes.
#
# This model serves as the foundational unit for grape production and tracking, enabling
# winemakers to monitor and manage specific vineyard sections with unique characteristics.
# Each vineyard block maintains its complete growing history and can produce grapes
# year after year. Key aspects include:
#
# - Tracking distinct vineyard sections with unique characteristics
# - Managing different grape varietals in specific locations
# - Recording harvest yields across multiple vintage years
# - Maintaining historical performance data
# - Supporting precise grape allocation to wine productions
#
# Key Associations:
# - Team: Belongs to a specific winery team for access control
# - Output: Links to wine batches through intake events
#
# Deleting a vineyard block is restricted if:
# - It has any associated intake events (to maintain wine batch traceability)
class VineyardBlock < ApplicationRecord
  include TriggersVineyardBlockAssessment
  include HasIssueHistory

  # Assessment functionality now handled by generic Assessment model
  # through polymorphic association

  belongs_to :team

  has_many :assessments, as: :assessable, dependent: :destroy
  has_many :assessment_issues, through: :assessments, dependent: :destroy
  has_many :intake_event_vineyard_blocks,
    dependent: :destroy
  has_many :intake_events,
    through: :intake_event_vineyard_blocks
  has_many :wine_batches,
    through: :intake_events

  has_many :measurements,
    -> { where(measurable_type: "VineyardBlock") },
    foreign_key: :measurable_id,
    dependent: :destroy

  has_many :sensory_evaluations,
    -> { where(evaluable_type: "VineyardBlock") },
    foreign_key: :evaluable_id,
    dependent: :destroy

  validates :name,
    presence: true,
    uniqueness: { scope: :team_id }

  before_save :process_vineyard_age
  after_create_commit :queue_initial_assessment

  def assessment
    # Return the most recent assessment for backward compatibility
    assessments.recent.first
  end

  def assessment=(assessment_data)
    # This method is kept for backward compatibility but now creates Assessment records
    case assessment_data
    when Hash
      assessments.create!(
        status: assessment_data[:status] || assessment_data["status"] || "ok",
        content: assessment_data[:text] || assessment_data["text"] || "",
        assessed_at: assessment_data[:assessed_at] || assessment_data["assessed_at"] || Time.current
      )
    else
      # Clear assessments if nil or invalid data
      assessments.destroy_all if assessment_data.nil?
    end
  end

  def update_assessment(status: nil, text: nil)
    current = assessment
    new_assessment = assessments.create!(
      status: status || current&.status || "ok",
      content: text || current&.content || "",
      assessed_at: Time.current
    )
    new_assessment
  end

  def queue_initial_assessment
    # Use the concern's locking mechanism to prevent duplicates
    # This ensures consistent behavior with automatic triggers
    Rails.logger.info("[ASSESSMENT TRIGGER] Queueing initial assessment for vineyard block #{id}")
    
    enqueue_vineyard_block_assessment_with_lock(
      vineyard_block: self,
      triggering_model: self.class.name,
      triggering_model_id: id,
      triggering_user_id: nil, # Initial assessments don't have a triggering user
      trigger_timestamp: Time.current
    )
  end

  def vineyard_blocks_to_assess
    [ self ]
  end

  def wine_batches_to_assess
    [ self ]
  end

  def should_trigger_assessment?
    # Only trigger on state changes, not every update
    # Don't trigger on assessment changes to prevent infinite loops
    saved_change_to_zipcode? || saved_change_to_name? || saved_change_to_vineyard_age?
  end

  def process_vineyard_age
    return if vineyard_age.blank?

    input = vineyard_age.to_s.strip.downcase   

    if input.match?(/^\d+$/)
      self.vineyard_age = "#{input} years"
    elsif match = input.match(/^(\d+)\s+months?\s+(\d+)\s+years?$/i)
      months = match[1].to_i
      years = match[2].to_i
      self.vineyard_age = "#{years} years #{months} months"
    elsif match = input.match(/^(\d+)\s+years?\s+(\d+)\s+months?$/i)
      years = match[1].to_i
      months = match[2].to_i
      self.vineyard_age = "#{years} years #{months} months"
    end
  end
end
