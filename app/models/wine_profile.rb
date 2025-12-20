# The WineProfile model represents the quality and style objectives for wines.
#
# This model establishes and maintains the target characteristics that guide wine
# production throughout the winemaking process. Each wine profile defines clear
# parameters for both measurable and subjective qualities. Key aspects include:
#
# - Defining target parameters for wine characteristics
# - Guiding decision-making throughout production
# - Supporting consistent wine style across vintages
# - Verifying final wine qualities before bottling
# - Maintaining production standards documentation
#
# Key Associations:
# - Team: Belongs to a specific winery team for access control
# - WineBatches: Optional association with batches in production
# - BottlingLots: Required association for finished wine
#
# Implementation Notes:
# - Wine Profiles are not required until the Bottling Event
# - Wine Batches with attached profiles cannot be blended
# - All Bottling Lots must have an associated profile
#
# Deleting a wine profile is restricted if:
# - It has any associated wine batches
# - It has any associated bottling lots
class WineProfile < ApplicationRecord
  belongs_to :team
  has_many :wine_batches
  has_many :bottling_lots

  TANNIN_LEVELS = %w[none low medium high].freeze
  BODY_LEVELS = %w[light medium full].freeze
  OAK_LEVELS = %w[none light medium heavy].freeze

  validates :name,
    presence: true,
    uniqueness: { scope: :team_id }
  validates :target_alcohol_percentage,
    presence: true,
    numericality: { greater_than: 0, less_than: 25 }
  validates :target_ph,
    presence: true,
    numericality: { greater_than: 2.5, less_than: 5 }
  validates :target_total_acidity_g_per_l,
    numericality: { greater_than: 0, allow_nil: true }
  validates :target_residual_sugar_g_per_l,
    numericality: { greater_than_or_equal_to: 0, allow_nil: true }
  validates :target_tannin_level,
    inclusion: { in: TANNIN_LEVELS, allow_nil: true }
  validates :target_body,
    inclusion: { in: BODY_LEVELS, allow_nil: true }
  validates :target_oak_influence,
    inclusion: { in: OAK_LEVELS, allow_nil: true }
  validates :target_aging_months,
    numericality: { greater_than: 0, only_integer: true, allow_nil: true }
  validates :target_case_production,
    numericality: { greater_than: 0, only_integer: true, allow_nil: true }
end
