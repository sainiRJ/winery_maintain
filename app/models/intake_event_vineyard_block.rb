# The IntakeEventVineyardBlock model tracks individual vineyard block contributions to intake events.
#
# This represents the many-to-many relationship between intake events and vineyard blocks,
# with specific metrics for each block's contribution including percentage, berry weight,
# cluster weight, and fruit condition.
class IntakeEventVineyardBlock < ApplicationRecord
  belongs_to :intake_event
  belongs_to :vineyard_block

  validates :percentage_quantity, 
    numericality: { greater_than: 0, less_than_or_equal_to: 100 }, 
    allow_nil: true
  validates :berry_weight, 
    numericality: { greater_than_or_equal_to: 0 }, 
    allow_nil: true
  validates :cluster_weight, 
    numericality: { greater_than_or_equal_to: 0 }, 
    allow_nil: true
end



