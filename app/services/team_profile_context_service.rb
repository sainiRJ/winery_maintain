class TeamProfileContextService
  def initialize(team)
    @team = team
  end

  def generate_context
    return "" unless @team.profile

    profile_data = @team.profile.profile_data
    context_parts = []
    
    Rails.logger.info("🔍 Generating team profile context for team #{@team.id}")
    Rails.logger.info("Profile data keys: #{profile_data.keys}")

    # Basic Information
    if profile_data["basic_info"]&.dig("winery_name").present?
      context_parts << "Winery: #{profile_data["basic_info"]["winery_name"]}"
    end

    # Location & Terroir
    location_info = []
    location_info << profile_data["location_terroir"]&.dig("state_province") if profile_data["location_terroir"]&.dig("state_province").present?
    location_info << profile_data["location_terroir"]&.dig("wine_region_name") if profile_data["location_terroir"]&.dig("wine_region_name").present?
    location_info << profile_data["location_terroir"]&.dig("ava") if profile_data["location_terroir"]&.dig("ava").present?
    location_info << profile_data["location_terroir"]&.dig("primary_soil_types") if profile_data["location_terroir"]&.dig("primary_soil_types").present?
    
    if location_info.any?
      context_parts << "Location: #{location_info.join(', ')}"
    end

    # Winemaking Approach
    winemaking_info = []
    if profile_data["winemaking_approach"]&.dig("winemaking_philosophies").present?
      philosophies = Array(profile_data["winemaking_approach"]["winemaking_philosophies"])
      winemaking_info << "Philosophies: #{philosophies.join(', ')}" if philosophies.any?
    end
    
    if profile_data["winemaking_approach"]&.dig("experience_level").present?
      experience_level = profile_data["winemaking_approach"]["experience_level"]
      # Convert canonical value to display value for user-friendly context
      # Canonical: "beginner", "intermediate", "advanced" -> Display: "< 5 years", "5-10 years", "10+ years"
      if TeamProfile::EXPERIENCE_LEVEL_MAPPING.key?(experience_level)
        experience_level = TeamProfile::EXPERIENCE_LEVEL_MAPPING[experience_level]
      end
      winemaking_info << "Experience: #{experience_level}"
    end
    
    if profile_data["winemaking_approach"]&.dig("irrigate").present?
      winemaking_info << "Irrigation: #{profile_data["winemaking_approach"]["irrigate"]}"
    end

    if winemaking_info.any?
      context_parts << "Winemaking: #{winemaking_info.join(', ')}"
    end

    # Processing Equipment
    equipment_info = []
    if profile_data["processing_equipment"]&.dig("press_type").present?
      press_type = profile_data["processing_equipment"]["press_type"]
      if press_type == "other" && profile_data["processing_equipment"]&.dig("press_type_other").present?
        equipment_info << "Press: #{profile_data["processing_equipment"]["press_type_other"]}"
      else
        equipment_info << "Press: #{press_type}"
      end
    end
    
    if profile_data["processing_equipment"]&.dig("optical_sorting_machine").present?
      equipment_info << "Optical Sorting: #{profile_data["processing_equipment"]["optical_sorting_machine"]}"
    end
    
    if profile_data["processing_equipment"]&.dig("crushing_destemming").present?
      equipment_info << "Crushing/Destemming: #{profile_data["processing_equipment"]["crushing_destemming"]}"
    end

    if equipment_info.any?
      context_parts << "Equipment: #{equipment_info.join(', ')}"
    end

    # Laboratory & Testing
    if profile_data["laboratory_testing"]&.dig("testing_methodology").present?
      context_parts << "Testing: #{profile_data["laboratory_testing"]["testing_methodology"]}"
    end

    # Production Details
    if profile_data["production_details"]&.dig("annual_production").present?
      context_parts << "Production: #{profile_data["production_details"]["annual_production"]} cases annually"
    end

    # Assistance Priorities
    if profile_data["assistance_priorities"]&.dig("assistance_priorities").present?
      priorities = Array(profile_data["assistance_priorities"]["assistance_priorities"])
      if priorities.any?
        context_parts << "Focus Areas: #{priorities.join(', ')}"
      end
    end

    if context_parts.any?
      context = "TEAM PROFILE CONTEXT:\n#{context_parts.join("\n")}\n\n"
      Rails.logger.info("✅ Generated team profile context: #{context.length} characters")
      Rails.logger.info("Context preview: #{context[0..200]}...")
      context
    else
      Rails.logger.info("⚠️ No team profile context generated - profile may be empty")
      ""
    end
  end
end
