# frozen_string_literal: true

# The BlendingEvent model represents the combination of multiple wine batches into
# a new blended batch.
#
# This model captures the process of combining multiple source wine batches into a
# single new batch, tracking volumes and maintaining complete traceability of all
# components. Each blending event creates a new wine batch while potentially consuming
# multiple source batches. Key aspects include:
#
# - Documenting source batches and their volume contributions
# - Managing vessel transfers from source to target
# - Maintaining volume accounting and traceability
# - Ensuring wine profile compliance rules
#
# Key Associations:
# - Team: For access control and data isolation
# - WineBatch (result): The newly created blended batch
# - BlendingEventBatches: Links to source batches with volume data
# - Source WineBatches: Through the join table
#
# Key Constraints:
# - All source batches must belong to the same team
# - Source batches cannot have wine profiles
# - Source batches cannot be in terminal states
#
# Deleting a blending event will automatically:
# - Delete the join records to source batches
# - Not delete any wine batches (source or result)
class BlendingEvent < ApplicationRecord
  include TriggersWineBatchAssessment

  belongs_to :user
  belongs_to :wine_batch  # The resulting blended batch

  has_many :blending_event_batches,
    dependent: :destroy
  has_many :source_wine_batches,
    through: :blending_event_batches,
    source: :wine_batch

  validates :output_liters,
    presence: true,
    numericality: { greater_than: 0 }
  validates :blended_at,
    presence: true

  validate :source_batches_have_no_profiles
  validate :source_batches_not_terminal

  private

  def wine_batches_to_assess
    # Assess both the resulting blend AND all source batches
    # Source batches need assessment because they're being consumed
    # Result batch needs assessment because it's newly created
    [ wine_batch ] + source_wine_batches.to_a
  end

  def should_trigger_assessment?
    # Skip if wine batch was just created (within same transaction)
    # WineBatch.after_create_commit already triggers initial assessment
    # This prevents duplicate assessments when both are created together
    # Check if BlendingEvent was created within 2 seconds of wine batch creation
    if wine_batch&.created_at && created_at
      time_diff = (created_at - wine_batch.created_at).abs
      return false if time_diff < 2.seconds
    end
    
    # Always trigger on blending updates as it's a critical quality decision point
    true
  end

  def source_batches_have_no_profiles
    if source_wine_batches.any?(&:wine_profile_id?)
      errors.add(:base, "Source batches cannot have wine profiles")
    end
  end

  def source_batches_not_terminal
    if source_wine_batches.any?(&:terminal_state?)
      errors.add(:base, "Source batches cannot be in terminal states")
    end
  end
end
