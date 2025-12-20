# frozen_string_literal: true

# The Vessel model represents physical wine storage and processing containers.
#
# This model tracks the various vessels used throughout wine production, from
# fermentation tanks to aging barrels. Each vessel maintains its complete usage
# history and specific capabilities. Key aspects include:
#
# - Managing different vessel types (oak barrels, fermentation tanks)
# - Tracking current wine batch assignments
# - Maintaining vessel-specific properties and capabilities
# - Supporting proper vessel selection for different wine stages
#
# Key Associations:
# - Team: Belongs to a specific winery team for access control
# - WineBatch: Optional link to currently stored wine
# - IntakeEvents: Tracks initial wine processing through join table
#
# Deleting a vessel will:
# - TODO: restrict deletion if it has any linking records
class Vessel < ApplicationRecord
  include TriggersWineBatchAssessment

  belongs_to :team
  belongs_to :current_wine_batch,
    class_name: "WineBatch",
    optional: true

  has_many :intake_event_vessels,
    dependent: :destroy
  has_many :intake_events,
    through: :intake_event_vessels

  has_many :measurements,
    -> { where(measurable_type: "Vessel") },
    foreign_key: :measurable_id,
    dependent: :destroy

  has_many :sensory_evaluations,
    -> { where(evaluable_type: "Vessel") },
    foreign_key: :evaluable_id,
    dependent: :destroy

  enum :vessel_type, {
    oak_barrel: "oak_barrel",
    fermentation_tank: "fermentation_tank"
  }

  validates :name,
    presence: true,
    uniqueness: { scope: :team_id }
  validates :capacity_liters,
    presence: true,
    numericality: { greater_than: 0 }

  def utilized_quantity_liters
    if current_utilization_liters.present? && current_utilization_liters > 0
      current_utilization_liters 
    elsif current_wine_batch.present?
      # Use eager loaded associations if available, otherwise fall back to query
      if association(:intake_event_vessels).loaded?
        # Use eager loaded data - filter in memory
        current_wine_batch_intake_vessels = intake_event_vessels.select do |iev|
          # Access intake_event - it should be eager loaded via the controller
          iev.intake_event&.wine_batch_id == current_wine_batch.id
        end
        current_wine_batch_intake_vessels.sum { |iev| iev.utilized_quantity_liters || 0 }
      else
        # Fall back to query if not eager loaded
        current_wine_batch_intake_vessels = intake_event_vessels
          .joins(:intake_event)
          .where(intake_events: { wine_batch_id: current_wine_batch.id })
        current_wine_batch_intake_vessels.sum(:utilized_quantity_liters)
      end
    else
      current_utilization_liters || 0
    end
  end

  # Scopes for vessel availability status
  scope :available, -> { where(current_wine_batch_id: nil) }
  
  scope :partial, -> { 
    where.not(current_wine_batch_id: nil)
         .where("current_utilization_liters > 0 AND current_utilization_liters < capacity_liters")
  }
  
  scope :full, -> {
    where.not(current_wine_batch_id: nil)
         .where("current_utilization_liters IS NULL OR current_utilization_liters >= capacity_liters")
  }

  # Type-specific property access
  def oak_type
    properties["oak_type"] if oak_barrel?
  end

  def cooper
    properties["cooper"] if oak_barrel?
  end

  def tank_type
    properties["tank_type"] if fermentation_tank?
  end

  private

  def wine_batches_to_assess
    # Assess both the wine batch being moved out and the one being moved in
    batches = []
    batches << current_wine_batch if current_wine_batch.present?

    # If we're changing wine batch assignment, also assess the previous batch
    if saved_change_to_current_wine_batch_id? && current_wine_batch_id_previously_was.present?
      previous_batch = WineBatch.find_by(id: current_wine_batch_id_previously_was)
      batches << previous_batch if previous_batch.present?
    end

    batches.compact.uniq
  end

  def should_trigger_assessment?
    # Skip if wine batch was just created (within same transaction)
    # WineBatch.after_create_commit already triggers initial assessment
    # This prevents duplicate assessments when both are created together
    # Check if the wine batch was created very recently (within 2 seconds of vessel update)
    if current_wine_batch&.created_at
      time_diff = (updated_at - current_wine_batch.created_at).abs
      if time_diff < 2.seconds
        return false
      end
    end
    
    # Only trigger when wine batch assignment changes
    # In after_commit, saved_change_to_current_wine_batch_id? should still be available
    saved_change_to_current_wine_batch_id?
  end
end
