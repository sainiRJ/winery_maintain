# frozen_string_literal: true

# The BottlingEventVessel model tracks which vessels were used for bottling and how much wine was taken from each.
#
# This model maintains the relationship between bottling events, vessels, and wine batches,
# tracking the exact volume of wine bottled from each vessel.
class BottlingEventVessel < ApplicationRecord
  belongs_to :bottling_event
  belongs_to :vessel
  belongs_to :wine_batch
  
  validates :bottling_volume_liters, 
    presence: true, 
    numericality: { greater_than: 0 }
end
