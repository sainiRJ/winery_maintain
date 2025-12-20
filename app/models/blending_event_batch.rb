# The BlendingEventBatch model tracks the contribution of each source batch
# in a blending operation.
#
# This join model captures the volume contributed by each source wine batch
# to a blending operation, maintaining precise records of blend composition
# for traceability. Each record represents one component of a blend with its
# exact volume contribution.
#
# Key Associations:
# - BlendingEvent: The blending operation this record is part of
# - WineBatch: The source batch that contributed volume
class BlendingEventBatch < ApplicationRecord
  belongs_to :blending_event
  belongs_to :wine_batch  # The source batch being blended

  validates :source_volume_liters,
    presence: true,
    numericality: { greater_than: 0 }

  validates :wine_batch_id,
    uniqueness: {
      scope: :blending_event_id,
      message: "can only be used once in a blend"
    }
end
