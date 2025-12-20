# frozen_string_literal: true

# The BottlingEventWineBatch model tracks which wine batches are included in a bottling event.
#
# This is a many-to-many relationship between bottling events and wine batches,
# allowing multiple wine batches to be bottled in a single bottling event.
class BottlingEventWineBatch < ApplicationRecord
  belongs_to :bottling_event
  belongs_to :wine_batch
  
  validates :wine_batch_id, uniqueness: { scope: :bottling_event_id }
end
