class SensoryEvaluation < ApplicationRecord
  belongs_to :team
  belongs_to :evaluable, polymorphic: true
  belongs_to :user
  belongs_to :work_order, optional: true

  has_many :sensory_evaluation_attachments, dependent: :destroy
  accepts_nested_attributes_for :sensory_evaluation_attachments, allow_destroy: true

  validates :evaluated_at, presence: true
  validates :evaluations, presence: true
  validates :evaluable, presence: true

  validate :validate_evaluations_format

  after_create :mark_work_order_completed
  after_update :mark_work_order_completed

  private

    def validate_evaluations_format
    return if evaluations.blank?

    # Ensure evaluations is a hash
    unless evaluations.is_a?(Hash)
      errors.add(:evaluations, "must be a hash")
      return
    end

    # Check for valid evaluation types
    valid_types = %w[taste appearance touch smell]
    invalid_types = evaluations.keys.map(&:to_s) - valid_types

    if invalid_types.any?
      errors.add(:evaluations, "invalid evaluation types: #{invalid_types.join(', ')}")
    end

    # Ensure at least one evaluation is provided
    if evaluations.empty?
      errors.add(:evaluations, "must include at least one evaluation")
      return
    end

    # Filter out empty values and only validate non-empty ones
    non_empty_evaluations = evaluations.reject { |_, value| value.blank? }

    # Ensure at least one evaluation is provided
    if non_empty_evaluations.empty?
      errors.add(:evaluations, "must include at least one evaluation")
      return
    end

    # Ensure non-empty values are valid
    non_empty_evaluations.each do |key, value|
      if value.blank?
        errors.add(:evaluations, "#{key} cannot be blank")
      end
    end
  end

  def mark_work_order_completed
    return unless work_order.present?

    # Only mark as completed if it's not already completed
    if work_order.status != "completed"
      work_order.update!(
        status: "completed",
        completion_date: Time.current,
        completer: user
      )
    end
  end
end
