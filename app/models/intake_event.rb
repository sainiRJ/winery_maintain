# frozen_string_literal: true

# The IntakeEvent model tracks the process of converting harvested grapes into wine.
#
# This represents a crucial transition point in winemaking where grapes from a vineyard
# block are processed into the initial stage of a wine batch. Each intake event captures
# essential information including:
# - The harvest's vintage year
# - Weight of harvested grapes (in kg)
# - Volume of juice/must after processing (in liters)
# - When the intake occurred (intake_at)
#
# Key Associations:
# - Source: Links to a specific vineyard block, from where grapes were harvested
# - Output: Creates and tracks a new wine batch
# - Storage: Tracks which vessels were used for initial processing/storage
#
# Deleting an intake event will automatically:
# - Delete the resulting wine batch
# - Delete intake_event_vessels many-to-many records
class IntakeEvent < ApplicationRecord
  include TriggersWineBatchAssessment
  include TriggersVineyardBlockAssessment

  belongs_to :user
  belongs_to :vineyard_block, optional: true
  belongs_to :wine_batch,
    dependent: :destroy

  has_many :intake_event_vineyard_blocks,
    dependent: :destroy
  has_many :vineyard_blocks,
    through: :intake_event_vineyard_blocks
  has_many :intake_event_vessels,
    dependent: :destroy
  has_many :vessels,
    through: :intake_event_vessels

  # Add callback to sync total_juice_quantity with wine_batch volume
  after_save :sync_wine_batch_volume, if: :should_sync_volume?

  validates :vintage_year,
    presence: true,
    numericality: {
      greater_than: 1900,
      less_than_or_equal_to: -> { Time.current.year + 1 }
    }
  validates :quantity_kg,
    numericality: { greater_than_or_equal_to: 0 },
    allow_nil: true
  validates :quantity_liters,
    numericality: { greater_than_or_equal_to: 0 },
    allow_nil: true
  validates :total_juice_quantity,
    numericality: { greater_than_or_equal_to: 0 },
    allow_nil: true
  validates :free_run_juice_quantity,
    numericality: { greater_than_or_equal_to: 0 },
    allow_nil: true
  validates :berry_weight,
    numericality: { greater_than_or_equal_to: 0 },
    allow_nil: true
  validates :cluster_weight,
    numericality: { greater_than_or_equal_to: 0 },
    allow_nil: true
  validates :intake_at,
    presence: true

  # Ensure intake is to a wine batch in the same team as the vineyard block
  validate :team_consistency

  private

  def should_sync_volume?
    # Only sync on updates to existing records, not on creation
    saved_change_to_total_juice_quantity? && !previous_changes.key?(:id)
  end

  def sync_wine_batch_volume
    return unless saved_change_to_total_juice_quantity?
    return if previous_changes.key?(:id) # Skip if this is a new record being created

    old_value, new_value = saved_change_to_total_juice_quantity
    old_value ||= 0 # Handle nil case for new records
    new_value ||= 0 # Handle nil case for deletions

    change_amount = new_value - old_value

    # Update the wine batch volume by the change amount
    wine_batch.increment!(:current_volume_liters, change_amount)
  end

  def wine_batches_to_assess
    [ wine_batch ]
  end

  def vineyard_blocks_to_assess
    blocks = vineyard_blocks.to_a
    blocks << vineyard_block if vineyard_block.present?
    blocks.uniq.compact
  end

  def should_trigger_assessment?
    # Skip if wine batch was just created (within same transaction)
    # WineBatch.after_create_commit already triggers initial assessment
    # This prevents duplicate assessments when both are created together
    # Check if IntakeEvent was created within 2 seconds of wine batch creation
    if wine_batch&.created_at && created_at
      time_diff = (created_at - wine_batch.created_at).abs
      return false if time_diff < 2.seconds
    end
    
    # Trigger on intake updates to assess grape quality and processing parameters
    true
  end

  def team_consistency
    return if wine_batch.nil?

    vineyard_blocks.each do |vineyard_block|
      if vineyard_block.team_id != wine_batch.team_id
        errors.add(:base, "Vineyard block #{vineyard_block.name} and wine batch must belong to the same team")
      end
    end

    if vineyard_block.present? && vineyard_block.team_id != wine_batch.team_id
      errors.add(:base, "Vineyard block #{vineyard_block.name} and wine batch must belong to the same team")
    end
  end
end
