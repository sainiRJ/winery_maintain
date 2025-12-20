class VineyardBlockReportService
  # Generates a comprehensive text report for a vineyard block
  # @param vineyard block [VineyardBlock] The vineyard block to generate a report for
  # @return [String] Human-readable text report
  def self.generate(vineyard_block)
    new(vineyard_block).generate
  end

  def initialize(vineyard_block)
    @vineyard_block = vineyard_block
  end

  def generate
    lines = []
    lines << "Vineyard BATCH REPORT: #{@vineyard_block.name}"
    lines << "=" * 20
    lines << ""

    # Basic information
    lines << "ID: #{@vineyard_block.id}"
    lines << "Variety: #{@vineyard_block.variety}"
    lines << "Important details: #{@vineyard_block.assessment}"
    lines << ""

    # Seasonal context
    lines.concat(seasonal_context_information)

    # Source information
    lines.concat(source_information)
    lines.concat(weather_information)
    lines.concat(sensory_evaluation_information)
    lines.concat(sensory_evaluations_data)

    # Measurements information
    lines.concat(measurements_chronology)

    # Work orders information
    lines.concat(work_orders_chronology)

    # Intake events information
    lines.concat(intake_events_chronology)
    lines.concat(completed_work_orders)

    lines.join("\n")
  end

  private

  def seasonal_context_information
    lines = []
    lines << "SEASONAL CONTEXT"
    lines << "----------------"

    # Always include current date
    lines << "Current Date: #{Date.today.strftime('%m-%d-%y')}"

    begin
      # Get growing season phase and context
      current_phase = GrowingSeasonService.current_phase
      phase_name = GrowingSeasonService.phase_name(current_phase)
      seasonal_context = GrowingSeasonService.seasonal_context(current_phase)
      focus_areas = GrowingSeasonService.seasonal_focus_areas(current_phase)

      lines << "Growing Season Phase: #{phase_name}"
      lines << "Seasonal Context: #{seasonal_context}"
      lines << "Focus Areas: #{focus_areas.join(', ')}"
    rescue => e
      # If GrowingSeasonService fails, just include date and zipcode
      Rails.logger.warn("GrowingSeasonService failed for vineyard block #{@vineyard_block.id}: #{e.message}")
      if @vineyard_block.zipcode.present?
        lines << "Location: Zipcode #{@vineyard_block.zipcode}"
      end
    end

    lines << "" # Blank line at the end
    lines
  end

def source_information
  lines = []
  lines << "SOURCE INFORMATION"
  lines << "------------------"
  lines << "Sourced directly from vineyard block: #{@vineyard_block.name}"

  lines << "  - Variety: #{@vineyard_block.variety}" if @vineyard_block.variety.present?
  lines << "  - Grower: #{@vineyard_block.grower}" if @vineyard_block.grower.present?
  lines << "  - Vine Spacing: #{@vineyard_block.vine_spacing}" if @vineyard_block.vine_spacing.present?
  lines << "  - Trellis System: #{@vineyard_block.trellis_system}" if @vineyard_block.trellis_system.present?
  lines << "  - Micro AVA: #{@vineyard_block.micro_ava}" if @vineyard_block.micro_ava.present?
  lines << "  - Sub AVA: #{@vineyard_block.sub_ava}" if @vineyard_block.sub_ava.present?
  lines << "  - Soil Type: #{@vineyard_block.soil_type}" if @vineyard_block.soil_type.present?
  lines << "  - Average Vigor: #{@vineyard_block.average_vigor}" if @vineyard_block.average_vigor.present?
  lines << "  - Clone: #{@vineyard_block.vine_clone}" if @vineyard_block.vine_clone.present?
  lines << "  - Rootstock #{@vineyard_block.rootstock}" if @vineyard_block.rootstock.present?
  lines << "  - Vineyard age #{@vineyard_block.vineyard_age}" if @vineyard_block.vineyard_age.present?

  if lines.length == 3 # Only header + separator + name were added
    lines << "  No additional source information available"
  end

  lines << ""
  lines
end


def weather_information
  lines = []
  lines << "WEATHER INFORMATION"
  lines << "-------------------"

  begin
    api_key = ENV.fetch("WEATHER_API_KEY")

    # Get current and 24-hour detailed forecast
    url_24hr = URI("https://api.weatherapi.com/v1/forecast.json?key=#{api_key}&q=#{@vineyard_block.zipcode}&days=1&aqi=no&alerts=no")
    res_24hr = Net::HTTP.get_response(url_24hr)
    data_24hr = JSON.parse(res_24hr.body)

    # Get 7-day forecast
    url_7day = URI("https://api.weatherapi.com/v1/forecast.json?key=#{api_key}&q=#{@vineyard_block.zipcode}&days=7&aqi=no&alerts=no")
    res_7day = Net::HTTP.get_response(url_7day)
    data_7day = JSON.parse(res_7day.body)

    if res_24hr.is_a?(Net::HTTPSuccess) && res_7day.is_a?(Net::HTTPSuccess)
      # Current Conditions
      current = data_24hr["current"]
      condition = current["condition"]

      lines << ""
      lines << "CURRENT CONDITIONS (#{current["last_updated"]}):"
      lines << "  - Temperature: #{current["temp_f"]} °F" if current["temp_f"]
      lines << "  - Feels Like: #{current["feelslike_f"]} °F" if current["feelslike_f"]
      lines << "  - Wind Chill: #{current["windchill_f"]} °F" if current["windchill_f"]
      lines << "  - Heat Index: #{current["heatindex_f"]} °F" if current["heatindex_f"]
      lines << "  - Humidity: #{current["humidity"]}%" if current["humidity"]
      lines << "  - Dew Point: #{current["dewpoint_f"]} °F" if current["dewpoint_f"]
      lines << "  - Wind: #{current["wind_kph"]} kph (#{current["wind_dir"]})" if current["wind_kph"] && current["wind_dir"]
      lines << "  - Wind Gusts: #{current["gust_kph"]} kph" if current["gust_kph"]
      lines << "  - Pressure: #{current["pressure_mb"]} mb" if current["pressure_mb"]
      lines << "  - Precipitation: #{current["precip_mm"]} mm" if current["precip_mm"]
      lines << "  - Cloud Cover: #{current["cloud"]}%" if current["cloud"]
      lines << "  - Visibility: #{current["vis_km"]} km" if current["vis_km"]
      lines << "  - UV Index: #{current["uv"]}" if current["uv"]
      lines << "  - Condition: #{condition["text"]}" if condition

      # 24-Hour Forecast
      if data_24hr["forecast"] && data_24hr["forecast"]["forecastday"] && data_24hr["forecast"]["forecastday"][0]
        forecast_day = data_24hr["forecast"]["forecastday"][0]
        hourly_data = forecast_day["hour"]

        lines << ""
        lines << "NEXT 24 HOURS - IMMEDIATE ACTIONS:"
        lines << ""
        lines << "CRITICAL PERIODS:"

        hourly_data.each do |hour|
          time = hour["time"].split(" ")[1] # Extract time part only
          temp = hour["temp_f"]
          humidity = hour["humidity"]
          rain_chance = hour["chance_of_rain"]
          condition_text = hour["condition"]["text"]
          precip = hour["precip_mm"]

          line = "  #{time} - #{condition_text}, #{temp}°F, #{humidity}% humidity, #{rain_chance}% rain chance"
          line += ", #{precip}mm" if precip && precip > 0
          lines << line
        end
      end

      # 7-Day Forecast
      if data_7day["forecast"] && data_7day["forecast"]["forecastday"]
        lines << ""
        lines << "7-DAY FORECAST - PLANNING:"
        lines << ""

        data_7day["forecast"]["forecastday"].each_with_index do |day, index|
          day_data = day["day"]
          date = day["date"]

          lines << "  DAY #{index + 1} (#{date}):"
          lines << "    - High: #{day_data["maxtemp_f"]}°F, Low: #{day_data["mintemp_f"]}°F, Avg: #{day_data["avgtemp_f"]}°F" if day_data["maxtemp_f"]
          lines << "    - Total Precipitation: #{day_data["totalprecip_in"]} inches" if day_data["totalprecip_in"]
          lines << "    - Rain Probability: #{day_data["daily_chance_of_rain"]}%" if day_data["daily_chance_of_rain"]
          lines << "    - Max Wind: #{day_data["maxwind_kph"]} kph" if day_data["maxwind_kph"]
          lines << "    - Average Humidity: #{day_data["avghumidity"]}%" if day_data["avghumidity"]
          lines << "    - UV Index: #{day_data["uv"]}" if day_data["uv"]
          lines << "    - Average Visibility: #{day_data["avgvis_miles"]} miles" if day_data["avgvis_miles"]
          lines << "    - Condition: #{day_data["condition"]["text"]}" if day_data["condition"]
          lines << ""
        end
      end

    else
      error_msg = ""
      if !res_24hr.is_a?(Net::HTTPSuccess)
        error_msg += "24-hour forecast: #{data_24hr["error"]&.dig("message") || 'Unknown error'}"
      end
      if !res_7day.is_a?(Net::HTTPSuccess)
        error_msg += "7-day forecast: #{data_7day["error"]&.dig("message") || 'Unknown error'}"
      end
      lines << "  Unable to fetch weather data: #{error_msg}"
    end
  rescue => e
    lines << "  Error retrieving weather data: #{e.message}"
  end

  lines << "" # Blank line at the end
  lines
end

def measurements_chronology
  lines = []
  lines << "MEASUREMENTS"
  lines << "-------------"

  measurements = @vineyard_block.measurements.order(:measured_at)

  if measurements.empty?
    lines << "No measurements recorded for this vineyard block."
  else
    measurements.each do |measurement|
      lines << "#{measurement.measured_at.strftime('%Y-%m-%d %H:%M')} - Measured by #{measurement.user.name}"

      # Add work order information if available
      if measurement.work_order.present?
        lines << "  Work Order: #{measurement.work_order.title} (ID: #{measurement.work_order.id})"
      end

      measurement.measurements.each do |key, value|
        begin
          measurement_type = MeasurementType.find(key)
          lines << "  - #{measurement_type.description}: #{value} #{measurement_type.unit}"
        rescue ActiveRecord::RecordNotFound
          lines << "  - #{key}: #{value}"
        end
      end

      lines << "  Notes: #{measurement.notes}" if measurement.notes.present?
      lines << ""
    end
  end

  lines << "" # Blank line at the end
  lines
end

def work_orders_chronology
  lines = []
  lines << "WORK ORDERS"
  lines << "------------"

  # Use polymorphic association to get work orders for this vineyard block
  work_orders = WorkOrder.where(workable: @vineyard_block).order(:created_at)

  if work_orders.empty?
    lines << "No work orders recorded for this vineyard block."
  else
    work_orders.each do |work_order|
      lines << "#{work_order.created_at.strftime('%Y-%m-%d %H:%M')} - #{work_order.title} (ID: #{work_order.id})"
      lines << "  Status: #{work_order.status}"
      lines << "  Type: #{work_order.type}"

      if work_order.target_date.present?
        lines << "  Target Date: #{work_order.target_date.strftime('%Y-%m-%d')}"
      end

      if work_order.completion_date.present?
        lines << "  Completed: #{work_order.completion_date.strftime('%Y-%m-%d %H:%M')}"
      end

      if work_order.description.present?
        lines << "  Description: #{work_order.description}"
      end

      # Add assignee information if available
      if work_order.assignee.present?
        lines << "  Assigned to: #{work_order.assignee.name}"
      end

      # Add completer information if available
      if work_order.completer.present?
        lines << "  Completed by: #{work_order.completer.name}"
      end

      # Add special details for Measurement Work Orders
      if work_order.is_a?(WorkOrders::MeasurementWorkOrder) && work_order.details["required_measurements"].present?
        measurement_names = work_order.details["required_measurements"].map do |m_type|
          type = MeasurementType.find(m_type)
          type ? type.description : m_type
        end
        lines << "  - Required measurements: #{measurement_names.join(', ')}"
      end


      # Add special details for Sensory Evaluation Work Orders
      if work_order.is_a?(WorkOrders::SensoryEvaluationWorkOrder) && work_order.details.present?
        details = work_order.details
        lines << "  - Sensory: #{details['taste']} | #{details['smell']} | #{details['appearance']}"
        lines << "  - Touch: #{details['touch']}" if details["touch"].present?
      end

      lines << ""
    end
  end

  lines << "" # Blank line at the end
  lines
end

def intake_events_chronology
  lines = []
  lines << "INTAKE EVENTS"
  lines << "--------------"

  # Get intake events for this vineyard block
  intake_events = []
  
  intake_event_blocks = @vineyard_block.intake_event_vineyard_blocks.includes(:intake_event).order('intake_events.intake_at')
  intake_event_blocks.each do |intake_event_block|
    intake_events << {
      intake_event: intake_event_block.intake_event,
      berry_weight: intake_event_block.berry_weight,
      cluster_weight: intake_event_block.cluster_weight,
      fruit_condition: intake_event_block.fruit_condition,
      percentage_quantity: intake_event_block.percentage_quantity
    }
  end
  
  old_intake_events = IntakeEvent.where(vineyard_block: @vineyard_block).order(:intake_at)
  old_intake_events.each do |intake_event|
    intake_events << {
      intake_event: intake_event,
      berry_weight: intake_event.berry_weight,
      cluster_weight: intake_event.cluster_weight,
      fruit_condition: intake_event.fruit_condition,
      percentage_quantity: 100.0
    }
  end
  
  intake_events.sort_by! { |event_data| event_data[:intake_event].intake_at }

  if intake_events.empty?
    lines << "No intake events recorded for this vineyard block."
  else
    intake_events.each do |event_data|
      intake_event = event_data[:intake_event]
      lines << "#{intake_event.intake_at.strftime('%Y-%m-%d %H:%M')} - Vintage #{intake_event.vintage_year} (ID: #{intake_event.id})"
      lines << "  Performed by: #{intake_event.user.name}"

      # Harvest quantities
      if intake_event.quantity_kg.present?
        lines << "  Grapes harvested: #{intake_event.quantity_kg} kg"
      end

      if intake_event.quantity_liters.present?
        lines << "  Juice/must produced: #{intake_event.quantity_liters} liters"
      end

      # Quality metrics
      if event_data[:berry_weight].present?
        lines << "  Berry weight: #{event_data[:berry_weight]} g"
      end

      if event_data[:cluster_weight].present?
        lines << "  Cluster weight: #{event_data[:cluster_weight]} g"
      end

      if event_data[:fruit_condition].present?
        lines << "  Fruit condition: #{event_data[:fruit_condition]}"
      end

      if event_data[:percentage_quantity].present?
        lines << "  Percentage contribution: #{event_data[:percentage_quantity]}%"
      end

      # Juice details
      if intake_event.total_juice_quantity.present?
        lines << "  Total juice: #{intake_event.total_juice_quantity} liters"
      end

      if intake_event.free_run_juice_quantity.present?
        lines << "  Free run juice: #{intake_event.free_run_juice_quantity} liters"
      end

      # Resulting wine batch
      if intake_event.wine_batch.present?
        lines << "  Resulting wine batch: #{intake_event.wine_batch.name} (ID: #{intake_event.wine_batch.id})"
      end

      # Vessels used
      if intake_event.vessels.any?
        vessel_names = intake_event.vessels.map(&:name).join(", ")
        lines << "  Vessels used: #{vessel_names}"
      end

      lines << ""
    end
  end

  lines << "" # Blank line at the end
  lines
end

def sensory_evaluation_information
  lines = []
  lines << "SENSORY EVALUATION WORK ORDERS"
  lines << "----------------------------"

  sensory_work_orders = @vineyard_block.team.work_orders
    .where(workable: @vineyard_block, type: "WorkOrders::SensoryEvaluationWorkOrder")
    .where.not(details: {})
    .order(created_at: :desc)

  if sensory_work_orders.any?
    sensory_work_orders.each do |work_order|
      target_date = work_order.target_date.strftime("%Y-%m-%d")
      assignee = work_order.assignee ? " (Assigned to: #{work_order.assignee.name})" : ""

      lines << "#{target_date}: #{work_order.title}#{assignee}"
      lines << "  - Status: #{work_order.status.titleize}"
      lines << "  - Description: #{work_order.description}"

      if work_order.details.present?
        details = work_order.details
        lines << "  - Sensory: #{details['taste']} | #{details['smell']} | #{details['appearance']}"
        lines << "  - Touch: #{details['touch']}" if details["touch"].present?
      end
      lines << ""
    end
  else
    lines << "No sensory evaluation work orders"
  end

  lines << ""
  lines
end

def sensory_evaluations_data
  lines = []
  lines << "SENSORY EVALUATIONS"
  lines << "------------------"

  # Get actual sensory evaluations (not work orders)
  sensory_evaluations = @vineyard_block.team.sensory_evaluations
    .where(evaluable: @vineyard_block)
    .includes(:user)
    .order(evaluated_at: :desc)
    .limit(10)

  if sensory_evaluations.any?
    sensory_evaluations.each do |evaluation|
      evaluated_date = evaluation.evaluated_at.strftime("%Y-%m-%d")
      evaluator = evaluation.user ? evaluation.user.name : "Unknown"

      lines << "#{evaluated_date} (by #{evaluator}):"

      # Show evaluation details
      if evaluation.evaluations.present?
        evaluation.evaluations.each do |type, value|
          if value.present? && value != "N/A"
            lines << "  - #{type.capitalize}: #{value}"
          end
        end
      end

      if evaluation.notes.present?
        lines << "  - Notes: #{evaluation.notes}"
      end

      lines << ""
    end
  else
    lines << "No sensory evaluations recorded"
  end

  lines << ""
  lines
end

  def completed_work_orders
    lines = []
    lines << "COMPLETED WORK ORDERS"
    lines << "-------------------"

    # Find completed work orders for this vineyard block
    work_orders = WorkOrder.where(
      workable_type: "VineyardBlock",
      workable_id: @vineyard_block.id,
      status: "completed"
    ).includes(:completer, :work_order_attachments).order(completion_date: :desc).limit(20)

    if work_orders.empty?
      lines << "No completed work orders"
    else
      work_orders.each do |work_order|
        completion_date = work_order.completion_date&.strftime("%Y-%m-%d %H:%M") || "Unknown"
        completer = work_order.completer ? " by #{work_order.completer.name}" : ""

        # Type without full namespace
        type = case work_order.type
        when WorkOrders::MeasurementWorkOrder.name
          "Measurement"
        when WorkOrders::AdditiveWorkOrder.name
          "Additive"
        when WorkOrders::SensoryEvaluationWorkOrder.name
          "Sensory Evaluation"
        when WorkOrders::VineyardBlockWorkOrder.name
          "Vineyard Block"
        else
          work_order.type.to_s.split("::").last.sub("WorkOrder", "")
        end

        lines << "#{completion_date}: #{work_order.title} [#{type}]#{completer}"
        lines << "  - Description: #{work_order.description}"

        # Add completion notes if present
        if work_order.completion_notes.present?
          lines << "  - Completion Notes: #{work_order.completion_notes}"
        end

        # Add special details based on work order type
        if work_order.is_a?(WorkOrders::MeasurementWorkOrder) && work_order.details["required_measurements"].present?
          measurement_names = work_order.details["required_measurements"].map do |m_type|
            type = MeasurementType.find(m_type)
            type ? type.description : m_type
          end
          lines << "  - Required measurements: #{measurement_names.join(', ')}"
        elsif work_order.is_a?(WorkOrders::AdditiveWorkOrder) && work_order.details.present?
          details = work_order.details
          lines << "  - Additive: #{details['additive_amount']} #{details['additive_unit']} #{details['additive_type']}" if details["additive_amount"].present?
        elsif work_order.is_a?(WorkOrders::SensoryEvaluationWorkOrder) && work_order.details.present?
          details = work_order.details
          lines << "  - Taste: #{details['taste']}" if details["taste"].present?
          lines << "  - Smell: #{details['smell']}" if details["smell"].present?
          lines << "  - Appearance: #{details['appearance']}" if details["appearance"].present?
          lines << "  - Touch: #{details['touch']}" if details["touch"].present?
        end

        # Add attachment information
        photos = work_order.work_order_attachments.where(file_type: "photo")
        documents = work_order.work_order_attachments.where(file_type: "document")
        if photos.any? || documents.any?
          lines << "  - Attachments:"
          lines << "    - Photos: #{photos.count} photo(s)" if photos.any?
          lines << "    - Documents: #{documents.count} document(s)" if documents.any?

          if documents.any?
            lines << "    - Document Content:"
            documents.each do |document|
              lines << "      - #{document.original_filename}: #{document.caption}"
              begin
                extractor = DocumentTextExtractorService.new(document)
                text_chunks = extractor.extract_text_chunks(max_chunk_size: 2000)
                text_chunks.each_with_index do |chunk, index|
                  lines << "        Chunk #{index + 1}: #{chunk.truncate(500)}"
                end
              rescue => e
                lines << "        Error extracting content: #{e.message}"
              end
            end
          end
        end
      end
    end
  end
end
