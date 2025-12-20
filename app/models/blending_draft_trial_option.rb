# frozen_string_literal: true

# The BlendingDraftTrialOption model represents a trial blend composition option.
#
# This model captures different blend composition options (Option 1, Option 2, etc.)
# with percentage breakdowns for each source batch. Users can create multiple options
# and select one as the final blend.
#
# Key Associations:
# - BlendingDraft: The draft this option belongs to
# - Trial Percentages: Percentage composition for each source batch
class BlendingDraftTrialOption < ApplicationRecord
  belongs_to :blending_draft

  has_many :trial_percentages, class_name: "BlendingDraftTrialPercentage", dependent: :destroy
  has_many :wine_batches, through: :trial_percentages

  validates :option_number, presence: true, uniqueness: { scope: :blending_draft_id }
  validates :option_number, numericality: { greater_than: 0 }
end



