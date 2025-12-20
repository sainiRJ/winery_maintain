# The BottlingLot model represents a discrete set of bottled wine from a specific bottling run.
#
# This model tracks the final packaged form of wine, maintaining complete traceability back
# through the production process. Each bottling lot represents a specific set of bottles
# produced in a single bottling run. Key aspects include:
#
# - Tracking finished wine inventory by specific bottling dates
# - Maintaining traceability from bottle to source wine batch
# - Managing bottle-specific attributes (size, count)
# - Supporting quality control and recall procedures
# - Ensuring complete production history access
#
# Key Associations:
# - Team: Belongs to a specific winery team for access control
# - WineBatch: Links to source wine through bottling event
# - BottlingEvent: Records the specific bottling operation details
#
# Deleting a bottling lot will automatically:
# - Delete the associated bottling event
class BottlingLot < ApplicationRecord
  belongs_to :team
  has_one :bottling_event,
    dependent: :destroy
  has_one :wine_batch,
    through: :bottling_event
  belongs_to :wine_profile, optional: true

  validates :name,
    presence: true,
    uniqueness: { scope: :team_id }
  validates :bottle_capacity_ml,
    presence: true,
    numericality: { greater_than: 0 }
  validates :bottle_count,
    presence: true,
    numericality: { greater_than: 0 }
end
