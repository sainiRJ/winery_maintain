class Measurement < ApplicationRecord
  include TriggersWineBatchAssessment
  include TriggersVineyardBlockAssessment
  
  # Use after_create to trigger assessments for new measurements only
  after_create :trigger_vineyard_block_assessment_for_new_measurement

  belongs_to :team
  belongs_to :measurable, polymorphic: true
  belongs_to :user
  belongs_to :work_order, optional: true

  validates :measured_at, presence: true
  validate :validate_measurements
  validate :validate_measurements_not_empty
  validate :measurable_presence

  private

  def wine_batches_to_assess
    case measurable_type
    when "WineBatch"
      measurable.present? ? [ measurable ] : []
    when "Vessel"
      measurable&.current_wine_batch.present? ? [ measurable.current_wine_batch ] : []
    else
      []
    end
  end

  def vineyard_blocks_to_assess
    case measurable_type
    when "VineyardBlock"
      measurable.present? ? [ measurable ] : []
    else
      []
    end
  end

  def validate_measurements
    return if measurements.nil?

    measurements.each do |key, value|
      unless MeasurementType::SUPPORTED.key?(key)
        errors.add(:measurements, "unknown measurement type: #{key}")
        next
      end

      spec = MeasurementType::SUPPORTED[key]

      begin
        case spec.type
        when :decimal
          BigDecimal(value.to_s)
        end
      rescue ArgumentError
        errors.add(:measurements, "invalid #{spec.type} value for #{key}: #{value}")
        next
      end

      if spec.range && !spec.range.include?(value.to_f)
        errors.add(:measurements, "#{key} value #{value} outside valid range #{spec.range}")
      end
    end
  end

  def validate_measurements_not_empty
    if measurements.nil? || measurements.empty?
      errors.add(:measurements, "must include at least one measurement")
    end
  end

  def measurable_presence
    if measurable.blank?
      errors.add(:measurable, "must be present")
    end
  end

  private

  def trigger_vineyard_block_assessment_for_new_measurement
    # Only trigger for vineyard block measurements
    return unless measurable_type == "VineyardBlock"
    
    # Get the user who caused this event
    triggering_user_id = user_id
    
    vineyard_blocks_to_assess.each do |vineyard_block|
      Rails.logger.info("VineyardBlockAssessment: Queuing AssessVineyardBlockJob for vineyard block #{vineyard_block.id} (from new measurement #{id})")
      AssessVineyardBlockJob.perform_later(vineyard_block.id, user_id: triggering_user_id)
    end
  end

end
