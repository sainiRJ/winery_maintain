class TeamProfileService
  class << self
    def update_section(team, section_key, field_updates)
      return error("Invalid section: #{section_key}") unless valid_section?(section_key)
      
      # Wrap in transaction with pessimistic locking to prevent race conditions
      ActiveRecord::Base.transaction do
        profile = ensure_profile(team)
        profile.lock!  # Pessimistic lock - prevents concurrent modifications
        
        # Get current section data (deep copy returned)
        current_section = profile.section_data(section_key)
        
        # Merge updates into current section data
        # Normalize values: convert year ranges to canonical values for experience_level, annual_production
        normalized_updates = field_updates.to_h.each_with_object({}) do |(key, value), hash|
          field_name = key.to_s
          if field_name == "experience_level"
            hash[field_name] = normalize_value(value)
          elsif field_name == "annual_production"
            hash[field_name] = normalize_annual_production(value)
          else
            hash[field_name] = normalize_value_simple(value)
          end
        end
        updated_section = current_section.merge(normalized_updates)
        
        if profile.update_section_data(section_key, updated_section)
          profile.reload  # Reload to get fresh data from database
          log_change(profile.team_id, section_key, field_updates)
          success(profile)
        else
          raise ActiveRecord::Rollback
          error(profile.errors.full_messages.join(", "))
        end
      end
    rescue ActiveRecord::StatementInvalid => e
      # Handle database errors
      Rails.logger.error("Database error updating team profile: #{e.message}")
      error("Database error: #{e.message}")
    end

    def update_field(team, section_key, field_name, value)
      update_section(team, section_key, { field_name => value })
    end

    def add_to_array_field(team, section_key, field_name, value)
      return error("Invalid section: #{section_key}") unless valid_section?(section_key)
      return error("Value cannot be empty") if value.blank?
      
      # Pre-flight validation: Check array type outside transaction to avoid lock if invalid
      # This is safe to read without lock for validation, but we'll re-validate inside transaction
      profile = team.profile
      if profile
        current_section = profile.section_data(section_key)
        current_array = current_section[field_name]
        
        # Type check: ensure field is array or nil
        unless current_array.nil? || current_array.is_a?(Array)
          return error("Field '#{field_name}' is not an array field (current type: #{current_array.class})")
        end
      end
      
      # Wrap in transaction with pessimistic locking
      ActiveRecord::Base.transaction do
        profile = ensure_profile(team)
        profile.lock!  # Pessimistic lock
        
        # Re-read section data with lock to ensure fresh data (prevent race conditions)
        current_section = profile.section_data(section_key)
        current_array = current_section[field_name]
        
        # Defensive validation: Re-check type after lock (in case of race condition)
        unless current_array.nil? || current_array.is_a?(Array)
          raise ActiveRecord::Rollback
          return error("Field '#{field_name}' is not an array field (current type: #{current_array.class})")
        end
        
        # Initialize or duplicate array (deep copy already done by section_data)
        updated_array = (current_array || []).dup
        
        # Normalize value based on field type
        normalized_value = case field_name.to_s
                           when "winemaking_philosophies"
                             normalize_winemaking_philosophy(value)
                           when "basic_testing_capabilities"
                             normalize_basic_testing(value)
                           when "advanced_testing"
                             normalize_advanced_testing(value)
                           when "assistance_priorities"
                             normalize_assistance_priority(value)
                           else
                             normalize_value_simple(value)
                           end
        
        # Add value if not already present
        updated_array << normalized_value unless updated_array.include?(normalized_value)
        
        updated_section = current_section.merge(field_name => updated_array)
        
        if profile.update_section_data(section_key, updated_section)
          profile.reload  # Reload to get fresh data
          log_change(profile.team_id, section_key, { field_name => "added: #{value}" })
          success(profile)
        else
          raise ActiveRecord::Rollback
          error(profile.errors.full_messages.join(", "))
        end
      end
    rescue ActiveRecord::StatementInvalid => e
      Rails.logger.error("Database error adding to array field: #{e.message}")
      error("Database error: #{e.message}")
    end

    def remove_from_array_field(team, section_key, field_name, value)
      return error("Invalid section: #{section_key}") unless valid_section?(section_key)
      
      # Query database directly to avoid cached destroyed records
      profile = TeamProfile.find_by(team_id: team.id)
      return error("Profile does not exist") unless profile
      
      # Pre-flight validation: Check if array is blank outside transaction for early exit optimization
      # This is safe to read without lock for validation, but we'll re-check inside transaction with lock
      current_section = profile.section_data(section_key)
      current_array = current_section[field_name]
      
      # Wrap in transaction with pessimistic locking
      ActiveRecord::Base.transaction do
        # Reload profile inside transaction to ensure fresh data
        profile = TeamProfile.find_by(team_id: team.id)
        return error("Profile does not exist") unless profile
        profile.lock!  # Pessimistic lock
        
        # Re-read section data with lock to ensure fresh data (prevent race conditions)
        current_section = profile.section_data(section_key)
        current_array = current_section[field_name]
        
        # Re-check if blank after lock (defensive check for race conditions)
        # Return early if still blank (no changes needed, but lock ensures we saw fresh data)
        return success(profile) if current_array.blank?
        
        # Normalize value before removing (to match what's in the array)
        normalized_value = case field_name.to_s
                           when "winemaking_philosophies"
                             normalize_winemaking_philosophy(value)
                           when "basic_testing_capabilities"
                             normalize_basic_testing(value)
                           when "advanced_testing"
                             normalize_advanced_testing(value)
                           when "assistance_priorities"
                             normalize_assistance_priority(value)
                           else
                             normalize_value_simple(value)
                           end
        
        updated_array = current_array.dup
        updated_array.delete(normalized_value)
        
        updated_section = current_section.merge(field_name => updated_array)
        
        if profile.update_section_data(section_key, updated_section)
          profile.reload  # Reload to get fresh data
          log_change(profile.team_id, section_key, { field_name => "removed: #{value}" })
          success(profile)
        else
          raise ActiveRecord::Rollback
          error(profile.errors.full_messages.join(", "))
        end
      end
    rescue ActiveRecord::StatementInvalid => e
      Rails.logger.error("Database error removing from array field: #{e.message}")
      error("Database error: #{e.message}")
    end

    private

    def valid_section?(section_key)
      TeamProfile::SECTIONS.key?(section_key.to_sym)
    end

    def ensure_profile(team)
      # Query database directly to avoid cached destroyed records
      # Use find_by to avoid exceptions if profile doesn't exist
      profile = TeamProfile.find_by(team_id: team.id)
      
      if profile
        profile
      else
        create_initial_profile(team)
      end
    end
    
    def create_initial_profile(team)
      team.create_profile!(profile_data: { "basic_info" => {} })
    end

    def normalize_value(value)
      return nil if value.nil?
      
      # Strip whitespace for strings
      normalized = value.is_a?(String) ? value.strip : value
      
      # Normalize experience_level: convert display values (year ranges) to canonical values
      # Accepts both "beginner"/"intermediate"/"advanced" and "< 5 years"/"5-10 years"/"10+ years"
      # Always stores canonical values in database
      if normalized.is_a?(String) && normalized.present?
        # Check if it's a display value (year range) and convert to canonical
        if TeamProfile::EXPERIENCE_LEVEL_REVERSE_MAPPING.key?(normalized)
          normalized = TeamProfile::EXPERIENCE_LEVEL_REVERSE_MAPPING[normalized]
        # If it's already a canonical value, keep it as-is (normalize case)
        elsif TeamProfile::EXPERIENCE_LEVEL_CANONICAL_VALUES.include?(normalized.downcase)
          normalized = normalized.downcase
        end
      end
      
      normalized
    end

    def normalize_annual_production(value)
      return nil if value.nil?
      
      # Strip whitespace
      normalized = value.is_a?(String) ? value.strip.downcase : value.to_s.downcase
      
      # Check if it matches a known variation
      if TeamProfile::ANNUAL_PRODUCTION_NORMALIZATION.key?(normalized)
        return TeamProfile::ANNUAL_PRODUCTION_NORMALIZATION[normalized]
      end
      
      # Check if it's already a canonical value (case-insensitive match)
      canonical_match = TeamProfile::ANNUAL_PRODUCTION_CANONICAL.find do |canonical|
        canonical.downcase == normalized
      end
      
      return canonical_match if canonical_match
      
      # If no match found, return the original stripped value
      value.is_a?(String) ? value.strip : value
    end

    def normalize_value_simple(value)
      return nil if value.nil?
      value.is_a?(String) ? value.strip : value
    end

    def normalize_winemaking_philosophy(value)
      return nil if value.nil?
      
      # Strip whitespace
      normalized = value.is_a?(String) ? value.strip.downcase : value.to_s.downcase
      
      # Check if it matches a known variation
      if TeamProfile::WINEMAKING_PHILOSOPHIES_NORMALIZATION.key?(normalized)
        return TeamProfile::WINEMAKING_PHILOSOPHIES_NORMALIZATION[normalized]
      end
      
      # Check if it's already a canonical value (case-insensitive)
      canonical_match = TeamProfile::WINEMAKING_PHILOSOPHIES_CANONICAL_VALUES.find do |canonical|
        canonical.downcase == normalized
      end
      
      return canonical_match if canonical_match
      
      # If no match found, return the original stripped value
      # (allows for custom philosophies in additional_philosophy field)
      value.is_a?(String) ? value.strip : value
    end

    def normalize_basic_testing(value)
      return nil if value.nil?
      
      # Strip whitespace
      normalized = value.is_a?(String) ? value.strip.downcase : value.to_s.downcase
      
      # Check if it matches a known variation
      if TeamProfile::BASIC_TESTING_NORMALIZATION.key?(normalized)
        return TeamProfile::BASIC_TESTING_NORMALIZATION[normalized]
      end
      
      # Check if it's already a canonical value (case-insensitive)
      canonical_match = TeamProfile::BASIC_TESTING_CANONICAL.find do |canonical|
        canonical.downcase == normalized
      end
      
      return canonical_match if canonical_match
      
      # If no match found, return the original stripped value
      value.is_a?(String) ? value.strip : value
    end

    def normalize_advanced_testing(value)
      return nil if value.nil?
      
      # Strip whitespace
      normalized = value.is_a?(String) ? value.strip.downcase : value.to_s.downcase
      
      # Check if it matches a known variation
      if TeamProfile::ADVANCED_TESTING_NORMALIZATION.key?(normalized)
        return TeamProfile::ADVANCED_TESTING_NORMALIZATION[normalized]
      end
      
      # Check if it's already a canonical value (case-insensitive)
      canonical_match = TeamProfile::ADVANCED_TESTING_CANONICAL.find do |canonical|
        canonical.downcase == normalized
      end
      
      return canonical_match if canonical_match
      
      # If no match found, return the original stripped value
      value.is_a?(String) ? value.strip : value
    end

    def normalize_assistance_priority(value)
      return nil if value.nil?
      
      # Strip whitespace
      normalized = value.is_a?(String) ? value.strip.downcase : value.to_s.downcase
      
      # Check if it matches a known variation
      if TeamProfile::ASSISTANCE_PRIORITIES_NORMALIZATION.key?(normalized)
        return TeamProfile::ASSISTANCE_PRIORITIES_NORMALIZATION[normalized]
      end
      
      # Check if it's already a canonical value (case-insensitive)
      canonical_match = TeamProfile::ASSISTANCE_PRIORITIES_CANONICAL.find do |canonical|
        canonical.downcase == normalized
      end
      
      return canonical_match if canonical_match
      
      # If no match found, return the original stripped value
      value.is_a?(String) ? value.strip : value
    end

    def log_change(team_id, section_key, field_updates)
      Rails.logger.info("TeamProfile updated: team=#{team_id} section=#{section_key} updates=#{field_updates.inspect}")
    end

    def success(profile)
      { success: true, profile: profile }
    end

    def error(message)
      { success: false, error: message }
    end
  end
end

