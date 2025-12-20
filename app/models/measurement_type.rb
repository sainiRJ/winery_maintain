# Represents a type of measurement that can be taken on a wine batch.
# Each measurement type defines the data type, valid range, unit of measurement
# and human-readable description. The available measurement types are defined
# as constants in the Measurement model.
class MeasurementType
  # @return [String] unique identifier for this measurement type
  attr_reader :id

  # @return [Symbol] data type (:decimal, etc)
  attr_reader :type

  # @return [Range, nil] valid range of values (if applicable)
  attr_reader :range

  # @return [String] unit of measurement
  attr_reader :unit

  # @return [String] human-readable description
  attr_reader :description

  attr_reader :wine, :vineyard

  # @param id [String] unique identifier for this measurement type
  # @param attributes [Hash] measurement type attributes
  # @option attributes [Symbol] :type data type
  # @option attributes [Range] :range valid range of values
  # @option attributes [String] :unit unit of measurement
  # @option attributes [String] :description human-readable description
  def initialize(id:, type:, range:, unit:, description:, wine:, vineyard:)
    @id = id
    @type = type
    @range = range
    @unit = unit
    @description = description
    @wine = wine
    @vineyard = vineyard
  end

  # Returns all available measurement types.
  #
  # @return [Array<MeasurementType>] list of all measurement types
  def self.all
    ALL
  end

  # Finds a specific measurement type by ID.
  #
  # @param id [String] measurement type ID
  # @return [MeasurementType, nil] the measurement type or nil if not found
  def self.find(id)
    SUPPORTED[id]
  end

  # Returns the minimum valid value for this measurement type.
  #
  # @return [Numeric, nil] minimum value or nil if no range defined
  def min_value
    range&.begin
  end

  # Returns the maximum valid value for this measurement type.
  #
  # @return [Numeric, nil] maximum value or nil if no range defined
  def max_value
    range&.end
  end
end

# List of supported measurement types.
#
# Adding new values here will make them available to measurements and work
# orders.
MeasurementType::ALL = [
  MeasurementType.new(
    id: "ph",
    type: :decimal,
    range: 2.8..4.5,
    unit: "pH",
    description: "pH level",
    wine: true,
    vineyard: true,
  ),
  MeasurementType.new(
    id: "titratable_acidity",
    type: :decimal,
    range: 2.0..15.0,
    unit: "g/L",
    description: "Titratable acidity",
    wine: true,
    vineyard: true,
  ),
  MeasurementType.new(
    id: "alcohol_percentage",
    type: :decimal,
    range: 0.0..25.0,
    unit: "%",
    description: "Alcohol by volume",
    wine: true,
    vineyard: false,
  ),
  MeasurementType.new(
    id: "brix",
    type: :decimal,
    range: 0.0..30.0,
    unit: "°Brix",
    description: "Brix level",
    wine: true,
    vineyard: true,
  ),
  MeasurementType.new(
    id: "residual_sugar",
    type: :decimal,
    range: 0.0..100.0,
    unit: "g/L",
    description: "Residual sugar",
    wine: true,
    vineyard: false,
  ),
  MeasurementType.new(
    id: "total_acidity",
    type: :decimal,
    range: 0.0..10.0,
    unit: "g/L",
    description: "Total acidity",
    wine: true,
    vineyard: true,
  ),
  MeasurementType.new(
    id: "free_so2",
    type: :decimal,
    range: 0.0..100.0,
    unit: "mg/L",
    description: "Free SO2",
    wine: true,
    vineyard: false,
  ),
  MeasurementType.new(
    id: "total_so2",
    type: :decimal,
    range: 0.0..200.0,
    unit: "mg/L",
    description: "Total SO2",
    wine: true,
    vineyard: false,
  ),
    MeasurementType.new(
    id: "malic_acid",
    type: :decimal,
    range: 0.0..20.0,
    unit: "g/L",
    description: "Malic Acid",
    wine: true,
    vineyard: true,
  ),
  MeasurementType.new(
    id: "temperature_celsius",
    type: :decimal,
    range: -10.0..100.0,
    unit: "°C",
    description: "Temperature",
    wine: true,
    vineyard: true
  ),
  MeasurementType.new(
    id: "temperature_fahrenheit",
    type: :decimal,
    range: 14.0..212.0,
    unit: "°F",
    description: "Temperature",
    wine: true,
    vineyard: true
  ),
  MeasurementType.new(
    id: "volatile_acidity",
    type: :decimal,
    range: 0.0..2.0, # Adjust the range if needed
    unit: "g/L",
    description: "Volatile Acidity",
    wine: true,
    vineyard: false
  ),
  MeasurementType.new(
    id: "density",
    type: :decimal,
    range: 0.985..1.120, # Common wine density range
    unit: "g/mL",
    description: "Density",
    wine: true,
    vineyard: false
  ),
  MeasurementType.new(
    id: "yeast_assimilable_nitrogen",
    type: :decimal,
    range: 0.0..500.0, # Typical range for YAN
    unit: "mg/L",
    description: "Yeast Assimilable Nitrogen",
    wine: true,
    vineyard: false
  )
]
MeasurementType::SUPPORTED = MeasurementType::ALL.map do |type|
  [ type.id, type ]
end.to_h
