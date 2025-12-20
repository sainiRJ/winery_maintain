# frozen_string_literal: true

# The BottlingContainer model represents the different types and sizes of containers used in bottling.
#
# This model tracks the specific containers (bottles, cans, etc.) used for each wine batch
# in a bottling event, including their size, volume, and quantity.
class BottlingContainer < ApplicationRecord
  belongs_to :bottling_event
  belongs_to :wine_batch
  
  validates :container_type, presence: true, inclusion: { in: %w[bottle can other] }
  validates :size, presence: true, numericality: { greater_than: 0 }
  validates :size_unit, presence: true, inclusion: { in: %w[ml l] }
  validates :total_volume_liters, presence: true, numericality: { greater_than: 0 }
  validates :volume_unit, presence: true, inclusion: { in: %w[liters gallons] }
  validates :quantity, presence: true, numericality: { greater_than: 0 }

  # Helper method to get size description
  def size_description
    case container_type
    when 'bottle'
      "#{size} #{size_unit.upcase} Bottle"
    when 'can'
      "#{size} #{size_unit.upcase} Can"
    when 'other'
      "#{size} #{size_unit.upcase} Container"
    end
  end

  # Helper method to get capacity in ML
  def capacity_ml
    case size_unit
    when 'ml'
      size.to_i
    when 'l'
      (size * 1000).to_i
    end
  end

  # Helper method to get capacity in liters
  def capacity_liters
    case size_unit
    when 'ml'
      size / 1000.0
    when 'l'
      size
    end
  end

  # Helper method to get total volume in liters (converting from gallons if needed)
  def total_volume_liters_converted
    case volume_unit
    when 'liters'
      total_volume_liters
    when 'gallons'
      total_volume_liters * 3.78541 # Convert gallons to liters
    end
  end

  private

end
