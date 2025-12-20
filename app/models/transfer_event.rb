# The TransferEvent model represents movements of wine between vessels during production.
#
# This model captures the movement of wine between different vessels, tracking both source
# and destination vessels along with volume changes. Each transfer event maintains a complete
# record of wine movement including:
# - Source and destination vessels involved
# - Volume of wine before and after transfer (losses)
# - State changes in the wine batch (e.g., moving from fermentation to aging)
# - Timing of the transfer
#
# Key Associations:
# - WineBatch: Links to the wine batch being transferred
# - Vessels: Tracks both source and destination vessels through join table
#   - Source vessels: Where wine was transferred from
#   - Destination vessels: Where wine was transferred to
#
# Deleting a transfer event will automatically:
# - Delete transfer_event_vessels many-to-many records
class TransferEvent < ApplicationRecord
  belongs_to :user
  belongs_to :wine_batch, optional: true

  has_many :transfer_event_wine_batches,
   dependent: :destroy
  has_many :wine_batches, 
    through: :transfer_event_wine_batches
  has_many :transfer_event_vessels,
    dependent: :destroy
  has_many :vessels,
    through: :transfer_event_vessels
  has_many :source_vessels,
    -> { where("transfer_event_vessels.role = ?", "source") },
    through: :transfer_event_vessels,
    source: :vessel
  has_many :destination_vessels,
    -> { where("transfer_event_vessels.role = ?", "destination") },
    through: :transfer_event_vessels,
    source: :vessel
  has_many :temporary_vessels,
    -> { where("transfer_event_vessels.role = ?", "temporary") },
    through: :transfer_event_vessels,
    source: :vessel

  enum :transfer_type, {
    direct: 'direct',
    topping_off: 'topping_off',
    rack_and_return: 'rack_and_return'
  }

  enum :fill_strategy, {
    sequential: 'sequential',
    custom: 'custom'
  }

  validates :input_liters,
    presence: true,
    numericality: { greater_than: 0 }
  validates :output_liters,
    presence: true,
    numericality: { greater_than: 0 }
  validates :transferred_at,
    presence: true

  def volume_loss
    read_attribute(:volume_loss) || (input_liters - output_liters)
  end
end
