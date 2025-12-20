class TeamProfileSerializer < ActiveModel::Serializer
  attributes :id, :team_id, :profile_data, :completion_percentage, 
             :section_status, :complete, :created_at, :updated_at

  belongs_to :team

  def completion_percentage
    object.completion_percentage
  end

  def section_status
    object.section_completion_status
  end

  def complete
    object.complete?
  end

  # Transform the profile_data to match frontend expectations
  def profile_data
    return {} if object.profile_data.blank?
    
    # Transform the data to match the frontend structure
    transformed_data = {}
    
    TeamProfile::SECTIONS.each do |section_key, section_config|
      section_data = object.profile_data[section_key.to_s] || {}
      
      # Map backend field names to frontend field names
      mapped_data = {}
      section_config[:fields].each do |field|
        frontend_field = map_field_name(field)
        value = section_data[field]
        
        # Transform experience_level: convert canonical values to display values
        if field == "experience_level" && value.present? && TeamProfile::EXPERIENCE_LEVEL_MAPPING.key?(value)
          value = TeamProfile::EXPERIENCE_LEVEL_MAPPING[value]
        end
        
        mapped_data[frontend_field] = value if section_data.key?(field)
      end
      
      transformed_data[section_key] = mapped_data if mapped_data.any?
    end
    
    transformed_data
  end

  private

  def map_field_name(backend_field)
    # Map backend field names to frontend field names
    field_mapping = {
      'winery_name' => 'wineryName',
      'state_province' => 'stateProvince',
      'wine_region_name' => 'wineRegionName',
      'primary_soil_types' => 'primarySoilTypes',
      'winemaking_philosophies' => 'winemakingPhilosophies',
      'additional_philosophy' => 'additionalPhilosophy',
      'experience_level' => 'experienceLevel',
      'press_type' => 'pressType',
      'press_type_other' => 'pressTypeOther',
      'optical_sorting_machine' => 'opticalSortingMachine',
      'crushing_destemming' => 'crushingDestemming',
      'filtration_systems' => 'filtrationSystems',
      'basic_testing_capabilities' => 'basicTestingCapabilities',
      'advanced_testing' => 'advancedTesting',
      'testing_methodology' => 'testingMethodology',
      'punch_down_tools' => 'punchDownTools',
      'pump_over_systems' => 'pumpOverSystems',
      'pigeage_equipment' => 'pigeageEquipment',
      'hoses_fittings' => 'hosesFittings',
      'transfer_systems' => 'transferSystems',
      'temperature_control' => 'temperatureControl',
      'cooling_heating' => 'coolingHeating',
      'monitoring_sensors' => 'monitoringSensors',
      'annual_production' => 'annualProduction',
      'production_challenges' => 'productionChallenges',
      'assistance_priorities' => 'assistancePriorities',
      'other_assistance' => 'otherAssistance'
    }
    
    field_mapping[backend_field] || backend_field
  end
end
