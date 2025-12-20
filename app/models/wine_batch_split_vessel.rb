# The WineBatchSplitVessel model tracks vessel assignments to split batches.
#
# This join model captures which vessels are assigned to each new batch
# created from a split operation. Vessels not assigned to any split remain
# in the original source batch.
#
# Key Associations:
# - WineBatchSplitBatch: The split batch this vessel is assigned to
# - Vessel: The vessel being assigned
class WineBatchSplitVessel < ApplicationRecord
  belongs_to :wine_batch_split_batch
  belongs_to :vessel

  validates :vessel_id,
    uniqueness: {
      scope: :wine_batch_split_batch_id,
      message: "can only be assigned to one split batch"
    }
end




