class TransferEventWineBatch < ApplicationRecord
  belongs_to :transfer_event
  belongs_to :wine_batch

  validates :old_state, presence: true
  validates :new_state, presence: true
  validates :wine_batch_id, uniqueness: { scope: :transfer_event_id }
end
