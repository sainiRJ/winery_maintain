# The TransferEventVessel model tracks which vessels were involved in wine transfers.
#
# This is a many-to-many relationship between transfer events and vessels, with each
# vessel having a specific role (source or destination).
class TransferEventVessel < ApplicationRecord
  belongs_to :transfer_event
  belongs_to :vessel
  belongs_to :wine_batch, optional: true

  ROLES = %w[source destination temporary].freeze

  validates :role,
    presence: true,
    inclusion: { in: ROLES }

  validates :vessel_id,
    uniqueness: {
      scope: [ :transfer_event_id, :role ],
      message: "can only be used once per role in a transfer"
    }
end
