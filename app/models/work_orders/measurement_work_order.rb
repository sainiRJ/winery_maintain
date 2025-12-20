class WorkOrders::MeasurementWorkOrder < WorkOrder
  validate :validate_required_measurements
  validate :validate_workable_type

  has_one :measurement, foreign_key: "work_order_id"

  # Add alias attributes to handle different workable types
  alias_attribute :wine_batch_id, :workable_id
  alias_attribute :vineyard_block_id, :workable_id
  alias_attribute :vessel_id, :workable_id
  alias_method :wine_batch, :workable
  alias_method :vineyard_block, :workable
  alias_method :vessel, :workable

  # Verify the measurement satisfies the work order requirements
  def validate_measurement(measurement)
    return false unless required_measurements_present?(measurement)
    return false unless measurement.workable_id == workable_id
    true
  end

  private

  def validate_required_measurements
    return if details["required_measurements"].nil?

    unless details["required_measurements"].is_a?(Array)
      errors.add(:details, "required_measurements must be an array")
      return
    end

    if details["required_measurements"].empty?
      errors.add(:details, "at least one required measurement must be specified")
      return
    end

    details["required_measurements"].each do |key|
      unless MeasurementType::SUPPORTED.key?(key)
        errors.add(:details, "unknown measurement type: #{key}")
      end
    end
  end

  def validate_workable_type
    unless [ "WineBatch", "VineyardBlock", "Vessel" ].include?(workable_type)
      errors.add(:workable_type, "must be WineBatch, VineyardBlock, or Vessel")
    end
  end

  def required_measurements_present?(measurement)
    details["required_measurements"].all? do |key|
      measurement.measurements.key?(key)
    end
  end
end
