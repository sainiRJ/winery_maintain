# frozen_string_literal: true

# The BlendingDraftSourceVessel model tracks source vessels and the amount
# to be taken from each for the blend.
#
# This model captures which source vessels will contribute to the blend and
# how much volume will be taken from each vessel.
#
# Key Associations:
# - BlendingDraft: The draft this vessel belongs to
# - Vessel: The source vessel
class BlendingDraftSourceVessel < ApplicationRecord
  belongs_to :blending_draft
  belongs_to :vessel

  validates :vessel_id, uniqueness: { scope: :blending_draft_id }
  validates :blend_amount_liters, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
end



