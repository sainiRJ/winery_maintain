Jbuilder.class_eval do
  # Renders the result of a paginated query over a model with its associated
  # pagination metadata.
  #
  # @param paginated_result [PaginationSupport::PaginatedResult] paginated result
  # @param partial [String] path to the partial for rendering individual items
  # @param as [Symbol] local variable name for the item in the partial
  # @param locals [Hash] additional local variables to pass to the partial
  #
  # @example
  #   # app/views/decks/index.json.jbuilder
  #   json.paginated @decks, partial: "decks/deck", as: :deck
  #   # With additional locals:
  #   json.paginated @users, partial: "team_users/team_user", as: :user, locals: { team: @team }
  def paginated(paginated_result, partial:, as:, locals: {})
    unless paginated_result.is_a?(PaginationSupport::PaginatedResult)
      # Be sure to pass the result of `paginate` to the view, i.e. the
      # PaginatedResult object, not the ActiveRecord::Relation.
      # @foo = paginate(Foo.all)
      # json.paginate @foo, partial: "foos/foo", as: :foo
      raise ArgumentError, "Expecting a PaginatedResult, got #{paginated_result.class}"
    end

    items paginated_result.items,
      partial: partial,
      as: as,
      locals: locals

    pagination paginated_result.metadata
  end

  # Converts a UTC time to the team's configured timezone and sets it as a JSON field
  # @param field_name [Symbol, String] The name of the JSON field
  # @param utc_time [Time, ActiveSupport::TimeWithZone, nil] The UTC time to convert
  # @param team [Team] The team whose timezone configuration to use
  #
  # @example
  #   json.time_in_team_timezone :measured_at, measurement.measured_at, measurement.team
  def time_in_team_timezone(field_name, utc_time, team)
    return set!(field_name, nil) if utc_time.blank? || team.blank?

    begin
      team_config = team.ensure_config
      team_timezone = ActiveSupport::TimeZone[team_config.timezone]

      unless team_timezone
        Rails.logger.warn "Invalid timezone '#{team_config.timezone}' for team #{team.id}, using UTC"
        team_timezone = ActiveSupport::TimeZone["UTC"]
      end

      # Convert UTC time to team timezone
      utc_time_obj = if utc_time.is_a?(ActiveSupport::TimeWithZone)
        utc_time.utc
      elsif utc_time.is_a?(Time)
        utc_time.utc
      else
        Time.parse(utc_time.to_s).utc
      end

      # Convert to team timezone and format as YYYY-MM-DDTHH:mm:ss
      time_in_team_tz = utc_time_obj.in_time_zone(team_timezone)
      formatted_time = time_in_team_tz.strftime("%Y-%m-%dT%H:%M:%S")
      
      # Ensure we're setting a string, not a time object
      set!(field_name, formatted_time.to_s)
    rescue => e
      Rails.logger.error "Failed to convert time '#{utc_time}' (class: #{utc_time.class}) to timezone '#{team_config&.timezone}': #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
      # On error, try to format the original time as a string to avoid default serialization
      if utc_time.respond_to?(:strftime)
        set!(field_name, utc_time.strftime("%Y-%m-%dT%H:%M:%S"))
      else
        set!(field_name, utc_time.to_s)
      end
    end
  end
end
