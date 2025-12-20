# frozen_string_literal: true

# The BlendingDraft model represents a draft workflow for creating blended wine batches.
#
# This model captures the 4-step workflow for blending multiple source wine batches
# into a new batch, with support for trial blend options, AI-assisted volume planning,
# and vessel allocation. Drafts can be saved at any step and finalized when ready.
#
# Key Associations:
# - Team: For access control and data isolation
# - User: The user creating the blend
# - WineProfile: Optional wine profile for the new blend
# - Source WineBatches: Through blending_draft_source_batches
# - Trial Options: Multiple blend composition options
# - Source/Destination Vessels: Vessel allocation for the blend
# - Attachments: Documents and photos
#
# Key Constraints:
# - current_step must be 1-4
# - Trial option percentages must sum to 100%
# - Target volume cannot exceed max blend amount
class BlendingDraft < ApplicationRecord
  belongs_to :team
  belongs_to :user
  belongs_to :wine_profile, optional: true

  has_many :blending_draft_source_batches, dependent: :destroy
  has_many :source_wine_batches, through: :blending_draft_source_batches, source: :wine_batch

  has_many :trial_options, class_name: "BlendingDraftTrialOption", dependent: :destroy

  has_many :source_vessels, class_name: "BlendingDraftSourceVessel", dependent: :destroy
  has_many :destination_vessels, class_name: "BlendingDraftDestinationVessel", dependent: :destroy

  has_many :attachments, class_name: "BlendingDraftAttachment", dependent: :destroy

  # Scopes
  scope :drafts, -> { where(is_draft: true) }
  scope :finalized, -> { where(is_draft: false) }

  # Validations
  validates :current_step, inclusion: { in: 1..4 }
  validate :percentages_sum_to_100, if: -> { current_step >= 2 && trial_options.any? }
  validate :target_volume_validation, if: -> { current_step >= 3 && target_volume_liters.present? }
  # validate :at_least_two_source_batches, if: -> { current_step >= 1 }

  def selected_trial_option
    trial_options.find_by(selected_option: true)
  end

  def selected_trial_option_number
    selected_trial_option&.option_number
  end

  # Calculate max blend amount = min(...maxBlendPerVarietal)
  # maxBlendPerVarietal = availableVolume / (percentage / 100)
  def max_blend_amount
    return 0 if source_wine_batches.empty? || selected_trial_option.nil?

    selected_trial_option.trial_percentages.map do |tp|
      batch = tp.wine_batch
      available_volume = batch.current_volume_liters || 0
      percentage = tp.percentage
      next 0 if percentage.zero?
      available_volume / (percentage / 100.0)
    end.compact.min || 0
  end

  private

  def percentages_sum_to_100
    trial_options.each do |option|
      total = option.trial_percentages.sum(:percentage)
      if (total - 100.0).abs > 0.01 # Allow small floating point differences
        errors.add(:base, "Trial option #{option.option_number} percentages must sum to 100% (currently #{total}%)")
      end
    end
  end

  def target_volume_validation
    max_amount = max_blend_amount
    if target_volume_liters > max_amount
      errors.add(:target_volume_liters, "exceeds available volume. Maximum blend amount is #{max_amount.round(2)} liters. Please adjust.")
    end
  end

  # def at_least_two_source_batches
  #   if source_wine_batches.count < 2
  #     errors.add(:base, "At least two source batches are required for blending")
  #   end
  # end
end



