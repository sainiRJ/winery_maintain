# frozen_string_literal: true

# Collection of team profile management tools
module Assistant::ToolsTeamProfile
  module Parameters
    SECTION_KEY = {
      type: "string",
      enum: TeamProfile::SECTIONS.keys.map(&:to_s),
      description: "The section of the team profile to update (basic_info, equipment, certifications, etc.)"
    }

    # Generate valid field names from all sections
    ALL_FIELDS = TeamProfile::SECTIONS.flat_map { |_section_key, config| config[:fields] }.uniq

    FIELD_NAME = {
      type: "string",
      enum: ALL_FIELDS,
      description: "The name of the field within the section to update. Must match one of the valid field names from the model."
    }

    VALUE = {
      type: "string",
      description: "The value to set for the field"
    }

    FIELD_UPDATES = {
      type: "object",
      description: "Hash of field names to values for bulk section updates",
      additionalProperties: {
        type: "string"
      }
    }
  end

  # Updates a single field in a team profile section
  UPDATE_FIELD_NAME = "update_team_profile_field"
  UPDATE_FIELD = Assistant::Tool.new(
    name: UPDATE_FIELD_NAME,
    description: "Updates a single field in a team profile section. Available sections: basic_info (winery_name), location_terroir (state_province, wine_region_name, ava, primary_soil_types), winemaking_approach (winemaking_philosophies [array], additional_philosophy, experience_level, irrigate), processing_equipment (press_type, press_type_other, optical_sorting_machine, crushing_destemming, filtration_systems), laboratory_testing (basic_testing_capabilities [array], advanced_testing [array], testing_methodology), cap_management (punch_down_tools, pump_over_systems, pigeage_equipment), transfer_movement (pumps, hoses_fittings, transfer_systems), quality_control (temperature_control, cooling_heating, monitoring_sensors), production_details (annual_production, production_challenges), assistance_priorities (assistance_priorities [array], other_assistance). Fields ending in _philosophies, _capabilities, or _priorities must be arrays. For experience_level: accepts canonical values ('beginner', 'intermediate', 'advanced') or display values ('< 5 years', '5-10 years', '10+ years') - backend stores canonical values.",
    parameters: {
      type: "object",
      properties: {
        section_key: Parameters::SECTION_KEY,
        field_name: Parameters::FIELD_NAME,
        value: Parameters::VALUE
      },
      required: [:section_key, :field_name, :value]
    }
  )

  # Updates multiple fields in a team profile section
  UPDATE_SECTION_NAME = "update_team_profile_section"
  UPDATE_SECTION = Assistant::Tool.new(
    name: UPDATE_SECTION_NAME,
    description: "Updates multiple fields in a team profile section at once",
    parameters: {
      type: "object",
      properties: {
        section_key: Parameters::SECTION_KEY,
        field_updates: Parameters::FIELD_UPDATES
      },
      required: [:section_key, :field_updates]
    }
  )

  # Adds a value to an array field in a team profile section
  ADD_TO_ARRAY_NAME = "add_to_team_profile_array"
  ADD_TO_ARRAY = Assistant::Tool.new(
    name: ADD_TO_ARRAY_NAME,
    description: "Adds a value to an array field in a team profile section (e.g., adding equipment, certifications)",
    parameters: {
      type: "object",
      properties: {
        section_key: Parameters::SECTION_KEY,
        field_name: Parameters::FIELD_NAME,
        value: Parameters::VALUE
      },
      required: [:section_key, :field_name, :value]
    }
  )

  # Removes a value from an array field in a team profile section
  REMOVE_FROM_ARRAY_NAME = "remove_from_team_profile_array"
  REMOVE_FROM_ARRAY = Assistant::Tool.new(
    name: REMOVE_FROM_ARRAY_NAME,
    description: "Removes a value from an array field in a team profile section",
    parameters: {
      type: "object",
      properties: {
        section_key: Parameters::SECTION_KEY,
        field_name: Parameters::FIELD_NAME,
        value: Parameters::VALUE
      },
      required: [:section_key, :field_name, :value]
    }
  )

  # List of all available team profile tools
  ALL = [
    UPDATE_FIELD,
    UPDATE_SECTION,
    ADD_TO_ARRAY,
    REMOVE_FROM_ARRAY
  ]

  # Return a hash with name and description for display purposes
  def self.human_friendly_tool_call(tool_call, order = {})
    arguments = tool_call.arguments.is_a?(Hash) ? tool_call.arguments : {}
    
    data = case tool_call.name
    when UPDATE_FIELD_NAME
      {
        name: "Update Team Profile Field",
        description: "Update #{arguments['field_name']} in #{arguments['section_key']} section"
      }
    when UPDATE_SECTION_NAME
      field_count = arguments['field_updates']&.keys&.length || 0
      {
        name: "Update Team Profile Section",
        description: "Update #{field_count} fields in #{arguments['section_key']} section"
      }
    when ADD_TO_ARRAY_NAME
      {
        name: "Add to Team Profile",
        description: "Add '#{arguments['value']}' to #{arguments['field_name']} in #{arguments['section_key']} section"
      }
    when REMOVE_FROM_ARRAY_NAME
      {
        name: "Remove from Team Profile",
        description: "Remove '#{arguments['value']}' from #{arguments['field_name']} in #{arguments['section_key']} section"
      }
    else
      {
        name: "Unknown tool",
        description: "n/a"
      }
    end

    data[:id] = order[:id] if order[:id].present?
    data
  end

  def self.human_friendly_tool_call_result(tool_call_result)
    data = Assistant::ToolsTeamProfile.human_friendly_tool_call(tool_call_result.tool_call)
    if tool_call_result.error?
      data[:error] = tool_call_result.error
    end
    data
  end
end
