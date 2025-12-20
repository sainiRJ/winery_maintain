# The IntakeEventVessel model tracks which vessels were used for initial processing/storage
# of a wine batch.
#
# This is a many-to-many relationship between intake events and vessels.
class IntakeEventVessel < ApplicationRecord
  belongs_to :intake_event
  belongs_to :vessel
  
  validates :utilized_quantity_liters,
    numericality: { greater_than_or_equal_to: 0 },
    allow_nil: true
end
