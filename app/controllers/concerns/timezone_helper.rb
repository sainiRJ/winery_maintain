module TimezoneHelper
  # Parses a time string in the team's configured timezone and converts it to UTC
  # @param time_string [String, Time, ActiveSupport::TimeWithZone] The time string to parse (e.g., "2024-01-15 14:30:00") or a Time object
  # @param team [Team] The team whose timezone configuration to use
  # @return [Time, nil] The parsed time in UTC, or nil if time_string is blank or invalid
  def parse_time_in_team_timezone(time_string, team)
    return nil if time_string.blank?

    # If it's already a Time object, assume it's already in UTC or convert it
    if time_string.is_a?(Time) || time_string.is_a?(ActiveSupport::TimeWithZone)
      return time_string.utc
    end

    team_config = team.ensure_config
    team_timezone = ActiveSupport::TimeZone[team_config.timezone]

    unless team_timezone
      Rails.logger.warn "Invalid timezone '#{team_config.timezone}' for team #{team.id}, using UTC"
      team_timezone = ActiveSupport::TimeZone["UTC"]
    end

    # Parse the time string in the team's timezone
    parsed_time = team_timezone.parse(time_string.to_s)

    # Convert to UTC
    parsed_time&.utc
  rescue ArgumentError, TypeError => e
    Rails.logger.error "Failed to parse time '#{time_string}' in timezone '#{team_config.timezone}': #{e.message}"
    nil
  end

  # Converts a UTC time to the team's configured timezone and formats it as YYYY-MM-DDTHH:mm
  # @param utc_time [Time, ActiveSupport::TimeWithZone, nil] The UTC time to convert
  # @param team [Team] The team whose timezone configuration to use
  # @return [String, nil] The formatted time string in the team's timezone (YYYY-MM-DDTHH:mm), or nil if utc_time is blank
  def convert_utc_to_team_timezone(utc_time, team)
    return nil if utc_time.blank?

    team_config = team.ensure_config
    team_timezone = ActiveSupport::TimeZone[team_config.timezone]

    unless team_timezone
      Rails.logger.warn "Invalid timezone '#{team_config.timezone}' for team #{team.id}, using UTC"
      team_timezone = ActiveSupport::TimeZone["UTC"]
    end

    # Convert UTC time to team timezone
    # Ensure we have a UTC time object
    utc_time_obj = if utc_time.is_a?(ActiveSupport::TimeWithZone)
      utc_time.utc
    elsif utc_time.is_a?(Time)
      utc_time.utc
    else
      Time.parse(utc_time.to_s).utc
    end

    # Convert to team timezone and format as YYYY-MM-DDTHH:mm:ss
    time_in_team_tz = utc_time_obj.in_time_zone(team_timezone)
    time_in_team_tz.strftime("%Y-%m-%dT%H:%M:%S")
  rescue ArgumentError, TypeError => e
    Rails.logger.error "Failed to convert time '#{utc_time}' to timezone '#{team_config.timezone}': #{e.message}"
    utc_time
  end
end

