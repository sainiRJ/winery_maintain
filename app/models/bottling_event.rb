# frozen_string_literal: true

# The BottlingEvent model represents the final stage of wine production when wine is
# packaged into bottles for distribution.
#
# This model captures the critical transition point where wine moves from bulk storage
# to individual bottles, creating traceable bottling lots. Each bottling event maintains
# the complete linkage between source wine batch and resulting bottled inventory.
#
# Key aspects include:
# - Documenting when and how wine was packaged into bottles
# - Creating traceable bottling lots for inventory tracking
# - Ensuring wine batches can only be bottled once
# - Maintaining team-level access control and data isolation
#
# Key Associations:
# - WineBatch: Links to the source wine being bottled (one batch per bottling)
# - BottlingLot: Creates inventory tracking unit for bottled wine
#
# Deleting a bottling event will automatically:
# - Delete the resulting bottling lot
class BottlingEvent < ApplicationRecord
  include TriggersWineBatchAssessment

  belongs_to :user
  belongs_to :bottling_lot, dependent: :destroy
  
  belongs_to :wine_batch, optional: true
  
  has_many :bottling_event_wine_batches, dependent: :destroy
  has_many :wine_batches, through: :bottling_event_wine_batches
  
  # New associations for vessel tracking
  has_many :bottling_event_vessels, dependent: :destroy
  has_many :vessels, through: :bottling_event_vessels
  
  # New associations for container tracking
  has_many :bottling_containers, dependent: :destroy

  validates :bottled_at, presence: true
  validate :team_consistency
  validate :wine_batch_consistency

  def all_wine_batches
    if wine_batch.present?
      [wine_batch] + wine_batches.to_a
    else
      wine_batches.to_a
    end
  end

  def legacy_bottling?
    wine_batch.present? && wine_batches.empty?
  end

  def multi_batch_bottling?
    wine_batches.any?
  end

  def containers_by_wine_batch
    bottling_containers.group_by(&:wine_batch)
  end

  private

  def wine_batches_to_assess
    all_wine_batches
  end

  def should_trigger_assessment?
    # Always trigger on bottling as it's the final quality gate
    true
  end

  def team_consistency
    return if all_wine_batches.empty? || bottling_lot.nil?

    all_wine_batches.each do |batch|
      if batch.team_id != bottling_lot.team_id
        errors.add(:base, "All wine batches must belong to the same team as the bottling lot")
        break
      end
    end
  end

  def wine_batch_consistency
    if wine_batch.present? && wine_batches.any?
      errors.add(:base, "Cannot use both legacy wine_batch and new wine_batches associations")
    end
  end
end
