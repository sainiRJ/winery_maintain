# The WineBatch model represents the central tracking unit for wine production.
#
# This model tracks the complete lifecycle of wine from initial grape processing
# through to bottling. Each wine batch maintains its full production history and
# can evolve through various states. Key aspects include:
#
# - Tracking wine's journey through production stages (pre-fermentation to bottled)
# - Managing vessel assignments for fermentation, aging, and storage
# - Maintaining complete production history through associated events
# - Supporting both single varietal wines and blends
# - Ensuring traceability from source grapes to final bottle
#
# Key Associations:
# - Team: Belongs to a specific winery team for access control
# - Source: Links to vineyard blocks through intake events
# - Storage: Tracks occupied vessels throughout production
# - Output: Links to bottling lot when wine is bottled
# - Wine profile: Optional profile that guides production (if set, wine batch
#   cannot be blended with other wine batches)
#
# Deleting a wine batch will automatically:
# - Delete associated intake, bottling, and blending events
# - Release (nullify) any occupied vessels
# - TODO: measurements
# - TODO: wine profile
class WineBatch < ApplicationRecord
  include TriggersWineBatchAssessment
  include HasIssueHistory
  belongs_to :source_wine_batch, class_name: "WineBatch", optional: true
  has_many :children_batches, class_name: "WineBatch", foreign_key: :source_wine_batch_id

  # For splits - when this batch is split into multiple batches
  has_many :wine_batch_splits,
    foreign_key: :source_wine_batch_id,
    dependent: :destroy

  # For splits - when this batch was created from a split
  has_one :wine_batch_split_batch,
    dependent: :destroy
  has_one :wine_batch_split,
    through: :wine_batch_split_batch



  belongs_to :team
  belongs_to :wine_profile,
    optional: true

  has_many :vineyard_blocks,
    through: :intake_events
  # Optional: Wine batches may have been created from blending events
  has_one :intake_event,
    dependent: :destroy
  has_many :transfer_event_wine_batches,
   dependent: :destroy
  has_many :transfer_events,
   through: :transfer_event_wine_batches
  has_one :bottling_event,
    dependent: :destroy
  has_one :bottling_lot,
    through: :bottling_event
  
  has_many :bottling_event_wine_batches, dependent: :destroy
  has_many :bottling_events, through: :bottling_event_wine_batches
  has_many :bottling_lots, through: :bottling_events
  # Nullify used vessels when destroyed
  has_many :current_vessels,
    class_name: "Vessel",
    foreign_key: :current_wine_batch_id,
    dependent: :nullify

  # For source batches that were blended into this batch
  has_one :originating_blending_event,
    class_name: "BlendingEvent",
    foreign_key: :wine_batch_id,
    inverse_of: :wine_batch

  # For when this batch gets blended into another batch
  has_one :blending_event_batch,
    dependent: :destroy
  has_one :resulting_blending_event,
    through: :blending_event_batch,
    source: :blending_event

  # The source batches that were blended to create this batch
  has_many :source_batch_contributions,
    through: :originating_blending_event,
    source: :blending_event_batches
  has_many :source_batches,
    through: :source_batch_contributions,
    source: :wine_batch

  # The batch this wine became part of through blending
  has_one :resulting_blend,
    through: :resulting_blending_event,
    source: :wine_batch

  has_many :measurements,
    -> { where(measurable_type: "WineBatch") },
    foreign_key: :measurable_id,
    dependent: :destroy

  has_many :sensory_evaluations,
    -> { where(evaluable_type: "WineBatch") },
    foreign_key: :evaluable_id,
    dependent: :destroy

  has_many :chats,
    dependent: :destroy

  has_many :assessments, as: :assessable, dependent: :destroy
  has_many :assessment_issues, through: :assessments

  validates :name,
    presence: true,
    uniqueness: { scope: :team_id }
  validates :state,
    presence: true
  validates :current_volume_liters,
    numericality: { greater_than_or_equal_to: 0 }
  validate :wine_profile_team_matches

  # Initial states based on PRD
  enum :state, {
    pre_fermentation: "pre_fermentation",
    fermentation: "fermentation",
    post_fermentation: "post_fermentation",
    aging: "aging",
    bottled: "bottled",     # Terminal state - no further modifications
    blended: "blended"      # Terminal state - no further modifications
  }

  after_create_commit :queue_initial_assessment

  def terminal_state?
    %w[bottled blended].include?(state)
  end

  def all_bottling_events
    if bottling_event.present?
      [bottling_event] + bottling_events.to_a
    else
      bottling_events.to_a
    end
  end

  def bottled?
    all_bottling_events.any?
  end

  def assessment
    # Return the most recent assessment for backward compatibility
    # Use eager loaded associations if available, otherwise fall back to query
    if association(:assessments).loaded?
      # Use eager loaded data - sort in memory
      assessments.sort_by { |a| a.assessed_at || Time.at(0) }.reverse.first
    else
      assessments.recent.first
    end
  end



  # @deprecated Use WineBatchAssessmentService.assess instead
  def update_assessment(status: nil, text: nil)
    current = assessment
    assessments.create!(
      content: text || current&.content || "",
      status: status || current&.status || "ok",
      user: nil, # TODO: Set this when we have current_user context
      assessed_at: Time.current
    )
  end

  def queue_initial_assessment
    # Use the concern's locking mechanism to prevent duplicates
    # This ensures consistent behavior with automatic triggers
    Rails.logger.info("[ASSESSMENT TRIGGER] Queueing initial assessment for wine batch #{id}")
    
    enqueue_wine_batch_assessment_with_lock(
      wine_batch: self,
      triggering_model: self.class.name,
      triggering_model_id: id,
      triggering_user_id: nil, # Initial assessments don't have a triggering user
      trigger_timestamp: Time.current
    )
  end

  def wine_batches_to_assess
    [ self ]
  end

  def should_trigger_assessment?
    # Only trigger on state changes, not every update
    # Skip on create - queue_initial_assessment already handles that
    return false if saved_change_to_id? && saved_change_to_id[0].nil?
    
    saved_change_to_state?
  end

  private

  def wine_profile_team_matches
    return if wine_profile.nil? || wine_profile.team_id == team_id
    errors.add(:wine_profile, "must belong to the same team")
  end
end
