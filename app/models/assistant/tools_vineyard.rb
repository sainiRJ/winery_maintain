# Collection of predefined tools
module Assistant::ToolsVineyard
  module Parameters
    TITLE = {
      type: "string",
      description: "Title of the work order"
    }

    DESCRIPTION = {
      type: "string",
      description: "Detailed description of the work order"
    }

    TARGET_DATE = {
      type: "string",
      format: "date",
      description: "Target date for completion in YYYY-MM-DD format"
    }

    VINEYARD_BLOCK_ID = {
      type: "integer",
      description: "ID of the vineyard block to transfer"
    }

    REQUIRED_MEASUREMENTS = {
      type: "array",
      items: {
        type: "string",
        enum: MeasurementType::SUPPORTED.keys
      },
      description: "List of required measurements to take"
    }

    MEASUREMENT_TYPE = {
      type: "string",
      enum: MeasurementType::SUPPORTED.keys,
      description: "Type of measurement being logged"
    }

    MEASUREMENT_VALUE = {
      type: "number",
      description: "Value of the measurement"
    }

    MEASURED_AT = {
      type: "string",
      format: "date-time",
      description: "Date and time when measurement was taken (ISO 8601 format). Optional, defaults to current time."
    }

    EVALUATIONS = {
      type: "object",
      description: "Sensory evaluation attributes",
      properties: {
        taste: {
          type: "string",
          description: "Taste description"
        },
        appearance: {
          type: "string",
          description: "Appearance description"
        },
        smell: {
          type: "string",
          description: "Smell description"
        },
        touch: {
          type: "string",
          description: "Touch/texture description"
        }
      }
    }

    EVALUATED_AT = {
      type: "string",
      format: "date-time",
      description: "Date and time when sensory evaluation was performed (ISO 8601 format). Optional, defaults to current time."
    }
  end

  # Creates a generic work order
  GENERIC_WORK_ORDER_NAME = "create_generic_work_order"
  GENERIC_WORK_ORDER = Assistant::Tool.new(
    name: GENERIC_WORK_ORDER_NAME,
    description: "Creates a generic work order without associating it with any specific resource",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE
      },
      required: [
        :title,
        :description,
        :target_date
      ]
    }
  )

  # Creates a measurement work order
  MEASUREMENT_WORK_ORDER_NAME = "create_measurement_work_order"
  MEASUREMENT_WORK_ORDER = Assistant::Tool.new(
    name: MEASUREMENT_WORK_ORDER_NAME,
    description: "Creates a work order for taking measurements of a wine batch",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE,
        vineyard_block_id: Parameters::VINEYARD_BLOCK_ID,
        required_measurements: Parameters::REQUIRED_MEASUREMENTS
      },
      required: [
        :title,
        :description,
        :target_date,
        :vineyard_block_id,
        :required_measurements
      ]
    }
  )

  # Creates an additive work order
  ADDITIVE_WORK_ORDER_NAME = "create_additive_work_order"
  ADDITIVE_WORK_ORDER = Assistant::Tool.new(
    name: ADDITIVE_WORK_ORDER_NAME,
    description: "Creates a work order for adding additives to a wine batch",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE,
        vineyard_block_id: Parameters::VINEYARD_BLOCK_ID,
        additive_type: {
          type: "string",
          enum: [ "so2", "nutrient_add", "inoculation", "chaptalization" ],
          description: "Type of additive to add"
        },
        additive_unit: {
          type: "string",
          description: "Unit of measurement for the additive"
        },
        additive_amount: {
          type: "number",
          description: "Amount of additive to add"
        }
      },
      required: [
        :title,
        :description,
        :target_date,
        :vineyard_block_id,
        :additive_type,
        :additive_unit,
        :additive_amount
      ]
    }
  )

  # Creates an sensory evaluation work order
  SENSORY_EVALUATION_WORK_ORDER_NAME = "create_sensory_evaluation_work_order"
  SENSORY_EVALUATION_WORK_ORDER = Assistant::Tool.new(
    name: SENSORY_EVALUATION_WORK_ORDER_NAME,
    description: "Creates a work order for adding sensory evaluation to a vineyard block",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE,
        vineyard_block_id: Parameters::VINEYARD_BLOCK_ID,
        smell: {
          type: "string",
          description: "Type of smell to add"
        },
        taste: {
          type: "string",
          description: "Taste for the sensory evaluation"
        },
        touch: {
          type: "string",
          description: "Touch of sensory evaluation to add"
        },
        appearance: {
          type: "string",
          description: "appearance of sensory evaluation to add"
        }
      },
      required: [
        :title,
        :description,
        :target_date,
        :vineyard_block_id,
        :smell,
        :taste,
        :touch,
        :appearance
      ]
    }
  )

  # Logs a measurement directly to the database
  LOG_MEASUREMENT_NAME = "log_measurement"
  LOG_MEASUREMENT = Assistant::Tool.new(
    name: LOG_MEASUREMENT_NAME,
    description: "Logs a measurement directly to the database when user provides a measurement value they just took",
    parameters: {
      type: "object",
      properties: {
        vineyard_block_id: Parameters::VINEYARD_BLOCK_ID,
        measurement_type: Parameters::MEASUREMENT_TYPE,
        measurement_value: Parameters::MEASUREMENT_VALUE,
        measured_at: Parameters::MEASURED_AT
      },
      required: [
        :vineyard_block_id,
        :measurement_type,
        :measurement_value
      ]
    }
  )

  # Logs a sensory evaluation directly to the database
  LOG_SENSORY_EVALUATION_NAME = "log_sensory_evaluation"
  LOG_SENSORY_EVALUATION = Assistant::Tool.new(
    name: LOG_SENSORY_EVALUATION_NAME,
    description: "Logs a sensory evaluation directly to the database when user provides sensory observations they just made",
    parameters: {
      type: "object",
      properties: {
        vineyard_block_id: Parameters::VINEYARD_BLOCK_ID,
        evaluations: Parameters::EVALUATIONS,
        evaluated_at: Parameters::EVALUATED_AT
      },
      required: [
        :vineyard_block_id,
        :evaluations
      ]
    }
  )

  # Weather Information Tool
  WEATHER_INFORMATION_TOOL_NAME = "get_weather_information"
  WEATHER_INFORMATION_TOOL = Assistant::Tool.new(
    name: WEATHER_INFORMATION_TOOL_NAME,
    description: "Fetches the current weather information for a vineyard block based on the zipcode.",
    parameters: {
      type: "object",
      properties: {
        vineyard_block_id: Parameters::VINEYARD_BLOCK_ID
      },
      required: [ :vineyard_block_id ]
    }
  )

  WORK_ORDERS = [
    GENERIC_WORK_ORDER,
    MEASUREMENT_WORK_ORDER,
    ADDITIVE_WORK_ORDER,
    SENSORY_EVALUATION_WORK_ORDER,
    LOG_MEASUREMENT,
    LOG_SENSORY_EVALUATION
  ]

  # List of all available tools
  ALL = WORK_ORDERS + [
    # other tools
    WEATHER_INFORMATION_TOOL
  ]

  # Return a hash with name and description for display purposes
  def self.human_friendly_tool_call(tool_call, order = {})
    # Ensure arguments is a hash and handle nil cases
    arguments = tool_call.arguments.is_a?(Hash) ? tool_call.arguments : {}
    description = arguments["description"] || "No description available"

    data = case tool_call.name
    when GENERIC_WORK_ORDER_NAME
      result = {
        name: "Create Generic Work Order",
        description: description
      }
      result[:id] = order[:id] if order[:id].present?
      result
    when MEASUREMENT_WORK_ORDER_NAME
      result = {
        name: "Create Measurement Work Order",
        description: description
      }
      result[:id] = order[:id] if order[:id].present?
      result
    when ADDITIVE_WORK_ORDER_NAME
      result = {
        name: "Create Additive Work Order",
        description: description
      }
      result[:id] = order[:id] if order[:id].present?
      result
    when SENSORY_EVALUATION_WORK_ORDER_NAME
      result = {
        name: "Create Sensory Evaluation Work Order",
        description: description
      }
      result[:id] = order[:id] if order[:id].present?
      result
    when LOG_MEASUREMENT_NAME
      {
        name: "Log Measurement",
        description: "Logged measurement directly to database"
      }
    when LOG_SENSORY_EVALUATION_NAME
      {
        name: "Log Sensory Evaluation",
        description: "Logged sensory evaluation directly to database"
      }
    when WEATHER_INFORMATION_TOOL_NAME
      {
        name: "Get Weather Information",
        description: "Retrieves the current weather report for the specified vineyard block."
      }
    else
      {
        name: "Unknown tool",
        description: "n/a"
      }
    end

    data
  end

  def self.human_friendly_tool_call_result(tool_call_result)
    tool_name = tool_call_result.tool_call.name
    
    # Route Team Profile tools to their specialized formatter
    if tool_name.start_with?("update_team_profile") || tool_name.start_with?("add_to_team_profile") || tool_name.start_with?("remove_from_team_profile")
      return Assistant::ToolsTeamProfile.human_friendly_tool_call_result(tool_call_result)
    end
    
    # Extract work order ID from the result data if available
    work_order_id = nil
    if tool_call_result.data.is_a?(Hash) && tool_call_result.data[:id]
      # Handle both work order objects and work order IDs
      work_order_id = tool_call_result.data[:id].respond_to?(:id) ? tool_call_result.data[:id].id : tool_call_result.data[:id]
    end

    data = Assistant::ToolsVineyard.human_friendly_tool_call(tool_call_result.tool_call, { id: work_order_id })
    if tool_call_result.error?
      data[:error] = tool_call_result.error
    end

    data
  end
end
