# frozen_string_literal: true

# The BlendingDraftTrialPercentage model tracks the percentage contribution
# of each source batch in a trial blend option.
#
# This model captures the percentage composition for each source wine batch
# within a specific trial option. All percentages in an option must sum to 100%.
#
# Key Associations:
# - BlendingDraftTrialOption: The trial option this percentage belongs to
# - WineBatch: The source batch contributing this percentage
class BlendingDraftTrialPercentage < ApplicationRecord
  belongs_to :blending_draft_trial_option
  belongs_to :wine_batch

  validates :percentage, presence: true, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
  validates :wine_batch_id, uniqueness: { scope: :blending_draft_trial_option_id }
end



