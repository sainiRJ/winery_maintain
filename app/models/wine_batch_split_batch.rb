# The WineBatchSplitBatch model tracks each new batch created from a split.
#
# This join model captures the name and volume for each new wine batch
# created from splitting a source batch. Each record represents one of the
# resulting batches from the split operation.
#
# For drafts, wine_batch_id will be null until the split is finalized.
#
# Key Associations:
# - WineBatchSplit: The split operation this record is part of
# - WineBatch: The new batch created from the split (optional for drafts)
# - WineBatchSplitVessels: Vessels assigned to this split batch
class WineBatchSplitBatch < ApplicationRecord
  belongs_to :wine_batch_split
  belongs_to :wine_batch, optional: true

  has_many :wine_batch_split_vessels,
    dependent: :destroy
  has_many :vessels,
    through: :wine_batch_split_vessels

  validates :name,
    presence: true,
    unless: -> { wine_batch_split&.is_draft? }
  # For drafts, allow empty name and 0 volume_liters
  validates :volume_liters,
    presence: true,
    numericality: { greater_than_or_equal_to: 0 },
    unless: -> { wine_batch_split&.is_draft? }
  # For drafts, only validate numericality if present
  validates :volume_liters,
    numericality: { greater_than_or_equal_to: 0 },
    allow_nil: true,
    if: -> { wine_batch_split&.is_draft? }

  validates :wine_batch_id,
    uniqueness: {
      scope: :wine_batch_split_id,
      message: "can only be used once in a split",
      allow_nil: true
    }
end




