# frozen_string_literal: true

# The BlendingDraftDestinationVessel model tracks destination vessels and
# the amount to be allocated to each for the blend.
#
# This model captures which destination vessels will receive the blended wine
# and how much volume will be allocated to each vessel.
#
# Key Associations:
# - BlendingDraft: The draft this vessel belongs to
# - Vessel: The destination vessel
class BlendingDraftDestinationVessel < ApplicationRecord
  belongs_to :blending_draft
  belongs_to :vessel

  validates :vessel_id, uniqueness: { scope: :blending_draft_id }
  validates :blend_amount_liters, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
end



