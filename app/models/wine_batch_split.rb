# frozen_string_literal: true

# The WineBatchSplit model represents the splitting of a single wine batch
# into multiple new batches.
#
# This model captures the process of dividing a source wine batch into
# multiple new batches, tracking volumes, vessel assignments, and maintaining
# complete traceability. Each split event creates multiple new wine batches
# while potentially leaving some vessels in the original batch.
#
# Key Associations:
# - Source WineBatch: The original batch being split
# - User: The user performing the split
# - WineBatchSplitBatches: Links to the new batches created from the split
# - Result WineBatches: Through the join table
#
# Key Constraints:
# - Source batch must belong to the same team
# - Source batch cannot be in terminal states
# - One draft per source_wine_batch (enforced by unique index)
class WineBatchSplit < ApplicationRecord
  include TriggersWineBatchAssessment

  belongs_to :source_wine_batch,
    class_name: "WineBatch"
  belongs_to :user

  has_many :wine_batch_split_batches,
    dependent: :destroy
  has_many :wine_batches,
    -> { where.not(wine_batch_split_batches: { wine_batch_id: nil }) },
    through: :wine_batch_split_batches,
    source: :wine_batch

  # Scopes
  scope :drafts, -> { where(is_draft: true) }
  scope :finalized, -> { where(is_draft: false) }

  # Validations - more lenient for drafts
  validates :split_at,
    presence: true,
    unless: :is_draft?
  validates :total_volume_liters,
    presence: true,
    numericality: { greater_than: 0 },
    unless: :is_draft?
  # For drafts, allow 0 or nil for total_volume_liters
  validates :total_volume_liters,
    numericality: { greater_than_or_equal_to: 0 },
    allow_nil: true,
    if: :is_draft?

  validate :source_batch_not_terminal
  validate :draft_validation

  private

  def wine_batches_to_assess
    # Assess both the source batch AND all resulting split batches
    # Source batch needs assessment because it's being modified
    # Result batches need assessment because they're newly created
    [ source_wine_batch ] + wine_batches.to_a
  end

  def should_trigger_assessment?
    # Don't trigger assessment for drafts, only for finalized splits
    !is_draft && true
  end

  def source_batch_not_terminal
    # Only validate for finalized splits, drafts can be saved even if source is terminal
    return if is_draft?
    
    if source_wine_batch&.terminal_state?
      errors.add(:base, "Source batch cannot be in terminal states")
    end
  end

  def draft_validation
    # For drafts, wine_batch_split_batches should have null wine_batch_id
    # For finalized splits, all wine_batch_split_batches should have wine_batch_id
    return if wine_batch_split_batches.empty? # Allow empty drafts
    
    if is_draft?
      wine_batch_split_batches.each do |batch|
        if batch.wine_batch_id.present?
          errors.add(:base, "Draft batches should not have wine_batch_id assigned")
        end
      end
    else
      wine_batch_split_batches.each do |batch|
        if batch.wine_batch_id.blank?
          errors.add(:base, "Finalized split batches must have wine_batch_id assigned")
        end
      end
    end
  end
end




