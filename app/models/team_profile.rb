# The TeamProfile model represents a team's winery profile information
# organized into logical sections with JSON storage for flexibility
class TeamProfile < ApplicationRecord
  belongs_to :team

  # Experience level mapping: canonical values (stored in DB) <-> display values (frontend)
  # Backend stores: "beginner", "intermediate", "advanced"
  # Frontend displays: "< 5 years", "5-10 years", "10+ years"
  EXPERIENCE_LEVEL_MAPPING = {
    # Canonical (backend) -> Display (frontend)
    "beginner" => "< 5 years",
    "intermediate" => "5-10 years",
    "advanced" => "10+ years"
  }.freeze

  EXPERIENCE_LEVEL_REVERSE_MAPPING = EXPERIENCE_LEVEL_MAPPING.invert.freeze

  EXPERIENCE_LEVEL_CANONICAL_VALUES = EXPERIENCE_LEVEL_MAPPING.keys.freeze
  EXPERIENCE_LEVEL_DISPLAY_VALUES = EXPERIENCE_LEVEL_MAPPING.values.freeze

  # Winemaking philosophies: canonical values expected by frontend
  # Frontend checkboxes expect exactly these values with capital first letters
  WINEMAKING_PHILOSOPHIES_CANONICAL_VALUES = [
    "Conventional",
    "Organic",
    "Biodynamic",
    "Natural"
  ].freeze

  # Common variations that should be normalized to canonical values
  WINEMAKING_PHILOSOPHIES_NORMALIZATION = {
    # Conventional variations
    "conventional" => "Conventional",
    "conventional methods" => "Conventional",
    "conventional winemaking" => "Conventional",
    "traditional" => "Conventional",
    "traditional methods" => "Conventional",

    # Organic variations
    "organic" => "Organic",
    "organic methods" => "Organic",
    "organic winemaking" => "Organic",
    "organic winemaking methods" => "Organic",
    "organic wine production" => "Organic",
    "certified organic" => "Organic",

    # Biodynamic variations
    "biodynamic" => "Biodynamic",
    "biodynamic methods" => "Biodynamic",
    "biodynamic winemaking" => "Biodynamic",
    "biodynamic practices" => "Biodynamic",
    "certified biodynamic" => "Biodynamic",

    # Natural variations
    "natural" => "Natural",
    "natural methods" => "Natural",
    "natural winemaking" => "Natural",
    "natural wine" => "Natural",
    "natural wine production" => "Natural",
    "minimal intervention" => "Natural",
    "low intervention" => "Natural"
  }.freeze

  # Laboratory testing equipment: canonical values expected by frontend
  # Source: app/src/app/(app)/team/profile/page.tsx:618, 641
  BASIC_TESTING_CANONICAL = [
    "Brix refractometer",
    "pH meter",
    "Thermometer",
    "Hydrometer",
    "Titration kit"
  ].freeze

  ADVANCED_TESTING_CANONICAL = [
    "Spectrophotometer",
    "Titration equipment",
    "HPLC",
    "GC-MS",
    "Microscope"
  ].freeze

  # Common variations for basic testing capabilities
  BASIC_TESTING_NORMALIZATION = {
    "brix refractometer" => "Brix refractometer",
    "refractometer" => "Brix refractometer",
    "brix meter" => "Brix refractometer",
    "ph meter" => "pH meter",
    "ph" => "pH meter",
    "thermometer" => "Thermometer",
    "temp sensor" => "Thermometer",
    "temperature sensor" => "Thermometer",
    "hydrometer" => "Hydrometer",
    "titration kit" => "Titration kit",
    "titration" => "Titration kit"
  }.freeze

  # Common variations for advanced testing equipment
  ADVANCED_TESTING_NORMALIZATION = {
    "spectrophotometer" => "Spectrophotometer",
    "spec" => "Spectrophotometer",
    "titration equipment" => "Titration equipment",
    "hplc" => "HPLC",
    "high performance liquid chromatography" => "HPLC",
    "gc-ms" => "GC-MS",
    "gcms" => "GC-MS",
    "gc ms" => "GC-MS",
    "gas chromatography" => "GC-MS",
    "gas chromatography mass spectrometry" => "GC-MS",
    "microscope" => "Microscope"
  }.freeze

  # Assistance priorities: canonical values expected by frontend
  # Source: app/src/app/(app)/team/profile/page.tsx:870-874
  ASSISTANCE_PRIORITIES_CANONICAL = [
    "Fermentation management",
    "Aging decisions",
    "Blending optimization",
    "Production scheduling",
    "Quality control"
  ].freeze

  # Common variations for assistance priorities
  ASSISTANCE_PRIORITIES_NORMALIZATION = {
    "fermentation management" => "Fermentation management",
    "fermentation" => "Fermentation management",
    "ferment management" => "Fermentation management",
    "managing fermentation" => "Fermentation management",
    "aging decisions" => "Aging decisions",
    "aging" => "Aging decisions",
    "barrel aging" => "Aging decisions",
    "blending optimization" => "Blending optimization",
    "blending" => "Blending optimization",
    "blend optimization" => "Blending optimization",
    "production scheduling" => "Production scheduling",
    "scheduling" => "Production scheduling",
    "production planning" => "Production scheduling",
    "quality control" => "Quality control",
    "quality" => "Quality control",
    "qc" => "Quality control",
    "quality assurance" => "Quality control"
  }.freeze

  # Annual production: canonical values expected by frontend
  # Source: app/src/app/(app)/team/profile/page.tsx:820
  ANNUAL_PRODUCTION_CANONICAL = [
    "<1K",
    "1K-5K",
    "5K-20K",
    "20K+"
  ].freeze

  # Common variations for annual production
  ANNUAL_PRODUCTION_NORMALIZATION = {
    # Less than 1K variations
    "less than 1000" => "<1K",
    "under 1000" => "<1K",
    "< 1000" => "<1K",
    "<1000" => "<1K",
    "less than 1k" => "<1K",
    "under 1k" => "<1K",
    "<1k" => "<1K",
    # 1K-5K variations
    "1000 to 5000" => "1K-5K",
    "1000-5000" => "1K-5K",
    "1k to 5k" => "1K-5K",
    "1k-5k" => "1K-5K",
    # 5K-20K variations
    "5000 to 20000" => "5K-20K",
    "5000-20000" => "5K-20K",
    "5k to 20k" => "5K-20K",
    "5k-20k" => "5K-20K",
    # 20K+ variations
    "over 20000" => "20K+",
    "more than 20000" => "20K+",
    "> 20000" => "20K+",
    ">20000" => "20K+",
    "over 20k" => "20K+",
    "more than 20k" => "20K+",
    ">20k" => "20K+",
    "20k+" => "20K+",
    "20k plus" => "20K+"
  }.freeze
  
  # Profile sections and their field definitions
  SECTIONS = {
    basic_info: {
      title: "Basic Information",
      fields: %w[winery_name],
      required: true
    },
    location_terroir: {
      title: "Location & Terroir", 
      fields: %w[state_province wine_region_name ava primary_soil_types],
      required: true
    },
    winemaking_approach: {
      title: "Winemaking Approach",
      fields: %w[winemaking_philosophies additional_philosophy experience_level irrigate],
      required: true
    },
    processing_equipment: {
      title: "Processing Equipment",
      fields: %w[press_type press_type_other optical_sorting_machine crushing_destemming filtration_systems],
      required: false
    },
    laboratory_testing: {
      title: "Laboratory & Testing",
      fields: %w[basic_testing_capabilities advanced_testing testing_methodology],
      required: false
    },
    cap_management: {
      title: "Cap Management Tools",
      fields: %w[punch_down_tools pump_over_systems pigeage_equipment],
      required: false
    },
    transfer_movement: {
      title: "Transfer & Movement Equipment",
      fields: %w[pumps hoses_fittings transfer_systems],
      required: false
    },
    quality_control: {
      title: "Quality Control & Monitoring",
      fields: %w[temperature_control cooling_heating monitoring_sensors],
      required: false
    },
    production_details: {
      title: "Production Details",
      fields: %w[annual_production production_challenges],
      required: false
    },
    assistance_priorities: {
      title: "Assistance Priorities",
      fields: %w[assistance_priorities other_assistance],
      required: false
    }
  }.freeze

  # Validations
  validates :team_id, presence: true, uniqueness: true
  validates :profile_data, presence: true
  
  # JSON schema validation
  validate :validate_profile_data_structure
  
  # Scopes
  scope :for_team, ->(team_id) { where(team_id: team_id) }
  
  # Methods
  
  # Get completion percentage for the profile
  def completion_percentage
    return 0 if profile_data.blank?
    
    total_fields = 0
    completed_fields = 0
    
    SECTIONS.each do |section_key, section_config|
      section_config[:fields].each do |field|
        total_fields += 1
        field_value = profile_data.dig(section_key.to_s, field)
        
        if field_value.present?
          if field_value.is_a?(Array)
            completed_fields += 1 if field_value.any?
          else
            completed_fields += 1
          end
        end
      end
    end
    
    return 0 if total_fields.zero?
    ((completed_fields.to_f / total_fields) * 100).round
  end
  
  # Get completion status for each section
  def section_completion_status
    SECTIONS.transform_values do |section_config|
      section_fields = section_config[:fields]
      completed_fields = 0
      
      section_fields.each do |field|
        field_value = profile_data.dig(section_config[:title].downcase.gsub(/\s+/, '_').to_sym, field)
        
        if field_value.present?
          if field_value.is_a?(Array)
            completed_fields += 1 if field_value.any?
          else
            completed_fields += 1
          end
        end
      end
      
      {
        title: section_config[:title],
        completed: completed_fields == section_fields.length,
        required: section_config[:required],
        progress: section_fields.length > 0 ? (completed_fields.to_f / section_fields.length * 100).round : 0
      }
    end
  end
  
  # Check if profile is complete (all required sections filled)
  def complete?
    required_sections = SECTIONS.select { |_, config| config[:required] }
    
    required_sections.all? do |section_key, section_config|
      section_fields = section_config[:fields]
      section_fields.all? do |field|
        field_value = profile_data.dig(section_key.to_s, field)
        field_value.present? && (field_value.is_a?(Array) ? field_value.any? : true)
      end
    end
  end
  
  # Get profile data for a specific section
  def section_data(section_key)
    # Return a deep copy to prevent mutation of original data
    section = profile_data[section_key.to_s]
    section ? deep_copy(section) : {}
  end
  
  # Update profile data for a specific section
  def update_section_data(section_key, data)
    # Create deep copy to avoid modifying frozen profile_data
    # After lock!, profile_data may be frozen, so read_attribute + deep_copy creates a new unfrozen hash
    current_data = deep_copy(read_attribute(:profile_data) || {})
    current_data[section_key.to_s] = data
    
    # Use update_columns to bypass frozen attribute checks after lock!
    # This directly updates the database columns (including updated_at) and in-memory attributes
    # Validations already ran before calling this method, so bypassing is safe here
    update_columns(profile_data: current_data, updated_at: Time.current)
  end
  
  # Get all profile data as a flat hash for API responses
  def flattened_data
    return {} if profile_data.blank?
    
    flattened = {}
    profile_data.each do |section, fields|
      fields.each do |field, value|
        flattened[field] = value
      end
    end
    flattened
  end

  # Transform profile_data for JSON serialization: convert canonical values to display values
  # Called automatically when rendering JSON responses
  def as_json(options = {})
    super(options).tap do |json|
      if json['profile_data'].is_a?(Hash)
        # Transform experience_level from canonical to display values
        winemaking_approach = json['profile_data']['winemaking_approach']
        if winemaking_approach.is_a?(Hash) && winemaking_approach['experience_level'].present?
          canonical_value = winemaking_approach['experience_level']
          if EXPERIENCE_LEVEL_MAPPING.key?(canonical_value)
            winemaking_approach['experience_level'] = EXPERIENCE_LEVEL_MAPPING[canonical_value]
          end
        end
      end
    end
  end
  
  private
  
  def deep_copy(obj)
    case obj
    when Hash
      obj.each_with_object({}) { |(key, value), hash| hash[key] = deep_copy(value) }
    when Array
      obj.map { |item| deep_copy(item) }
    else
      obj
    end
  end
  
  def validate_profile_data_structure
    return if profile_data.blank?
    
    unless profile_data.is_a?(Hash)
      errors.add(:profile_data, "must be a hash")
      return
    end
    
    profile_data.each do |section, fields|
      unless fields.is_a?(Hash)
        errors.add(:profile_data, "section '#{section}' must contain a hash of fields")
        next
      end
      
      # Validate field types based on expected data
      fields.each do |field, value|
        validate_field_value(field, value)
      end
    end
  end
  
  def validate_field_value(field, value)
    case field
    when /_capabilities$/, /_philosophies$/, /_priorities$/
      unless value.is_a?(Array) || value.blank?
        errors.add(:profile_data, "field '#{field}' must be an array")
      end
    when /_type$/, /_level$/, /_frequency$/
      # These are typically strings, allow any value
    else
      # Default validation - allow strings, arrays, or blank values
      unless value.is_a?(String) || value.is_a?(Array) || value.blank?
        errors.add(:profile_data, "field '#{field}' must be a string, array, or blank")
      end
    end
  end
end
