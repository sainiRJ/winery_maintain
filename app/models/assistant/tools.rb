# Collection of predefined tools
module Assistant::Tools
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

    WINE_BATCH_ID = {
      type: "integer",
      description: "ID of the wine batch to transfer"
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

  # Creates a transfer work order
  TRANSFER_WORK_ORDER_NAME = "create_transfer_work_order"
  TRANSFER_WORK_ORDER = Assistant::Tool.new(
    name: TRANSFER_WORK_ORDER_NAME,
    description: "Creates transfer work orders (direct, rack_and_return, topping_off). " \
      "CRITICAL: Use vessel data from context immediately - vessel IDs, names, current_utilization_liters, capacity_liters are in context. " \
      "Never re-ask for info already provided. For 'full amount', use EXACT current_utilization_liters from context (not capacity). " \
      "For direct transfers: Show all available empty vessels immediately when requested (from 'Available Empty Vessels' section in context). " \
      "Display structured tables: ID | Name | Location | Type | Utilization/Capacity. " \
      "Generate title/description defaults if missing. Show summary with per-vessel transfer volume and final utilization. " \
      "topping_off: Even distribution (total_input ÷ destinations), final utilization unchanged unless customized.",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE,
        wine_batch_id: Parameters::WINE_BATCH_ID,
        transfer_type: {
          type: "string",
          enum: ["direct", "rack_and_return", "topping_off"],
          description: "Type of transfer: 'direct' transfers to empty destination vessels, 'rack_and_return' uses a temporary vessel then returns to source, 'topping_off' distributes to same-batch vessels"
        },
        source_vessels: {
          type: "array",
          description: "List of source vessels with transfer volumes. Initially include ALL vessels from the wine batch that have wine (current_utilization_liters > 0), with volume_liters equal to each vessel's current_utilization_liters. User can then exclude vessels or modify volumes. Each source vessel should show its ID, name, current utilization, and capacity when presenting to user.",
          items: {
            type: "object",
            properties: {
              vessel_id: {
                type: "integer",
                description: "ID of the source vessel"
              },
              volume_liters: {
                type: "number",
                description: "Volume to transfer FROM this source vessel in liters. Initially default to the vessel's current_utilization_liters, but user can modify this value."
              }
            },
            required: ["vessel_id", "volume_liters"]
          }
        },
        destination_vessels: {
          type: "array",
          description: "List of destination vessels (required for 'direct' and 'topping_off' types). For 'direct': empty vessels. For 'topping_off': same batch vessels. Each should specify the volume transferred TO it and optionally the final utilization.",
          items: {
            type: "object",
            properties: {
              vessel_id: {
                type: "integer",
                description: "ID of the destination vessel"
              },
              volume_liters: {
                type: "number",
                description: "Volume transferred TO this destination vessel in liters"
              },
              final_utilization: {
                type: "number",
                description: "Final utilization of this vessel after transfer completes (optional, can be customized)"
              }
            },
            required: ["vessel_id", "volume_liters"]
          }
        },
        temporary_vessels: {
          type: "array",
          description: "List of temporary vessels (required for 'rack_and_return' type only). Temporary vessels receive wine temporarily during transfer.",
          items: {
            type: "object",
            properties: {
              vessel_id: {
                type: "integer",
                description: "ID of the temporary vessel"
              },
              volume_liters: {
                type: "number",
                description: "Volume transferred TO this temporary vessel in liters"
              }
            },
            required: ["vessel_id", "volume_liters"]
          }
        },
        volume_loss: {
          type: "number",
          description: "Volume loss during transfer in liters (optional - if not provided, will be calculated as input - output). User should be prompted to enter this value."
        },
        future_state: {
          type: "string",
          enum: ["pre_fermentation", "fermentation", "post_fermentation", "aging", "bottled", "blended"],
          description: "The new state the wine batch will transition to after this transfer (optional - if not provided, will remain in current state). Valid states: pre_fermentation, fermentation, post_fermentation, aging, bottled, blended"
        },
        notes: {
          type: "string",
          description: "Optional notes for the transfer"
        }
      },
      required: [
        :title,
        :description,
        :target_date,
        :wine_batch_id,
        :transfer_type,
        :source_vessels
      ]
    }
  )

  # Split transfer tools by type for clarity and minimal params
  DIRECT_TRANSFER_WORK_ORDER_NAME = "create_direct_transfer_work_order"
  DIRECT_TRANSFER_WORK_ORDER = Assistant::Tool.new(
    name: DIRECT_TRANSFER_WORK_ORDER_NAME,
    description: "Creates a direct transfer work order (sources -> empty destination vessels) with sequential distribution. Always collect a Title; if not provided, suggest 'Direct transfer from [Vessels]'.",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE,
        wine_batch_id: Parameters::WINE_BATCH_ID,
        source_vessels: {
          type: "array",
          items: {
            type: "object",
            properties: {
              vessel_id: { type: "integer" },
              volume_liters: { type: "number" }
            },
            required: [ :vessel_id, :volume_liters ]
          }
        },
        destination_vessels: {
          type: "array",
          description: "Empty destination vessels (sequentially filled).",
          items: {
            type: "object",
            properties: { vessel_id: { type: "integer" }, final_utilization: { type: "number" } },
            required: [ :vessel_id ]
          }
        },
        volume_loss: { type: "number" },
        future_state: { type: "string" },
        notes: { type: "string" }
      },
      required: [ :title, :description, :target_date, :wine_batch_id, :source_vessels, :destination_vessels ]
    }
  )

  RACK_AND_RETURN_TRANSFER_WORK_ORDER_NAME = "create_rack_and_return_transfer_work_order"
  RACK_AND_RETURN_TRANSFER_WORK_ORDER = Assistant::Tool.new(
    name: RACK_AND_RETURN_TRANSFER_WORK_ORDER_NAME,
    description: "Creates a rack-and-return work order using temporary empty vessels, then returning wine back to source vessels (which become destination vessels). Always show destination vessel details in summaries with ID, name, location, type, capacity, current utilization, returned volume, and final utilization - user can customize returned volume and final utilization per source vessel. Always collect a Title; if not provided, suggest 'Rack-and-return – [Vessels]'.",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE,
        wine_batch_id: Parameters::WINE_BATCH_ID,
        source_vessels: {
          type: "array",
          items: {
            type: "object",
            properties: { vessel_id: { type: "integer" }, volume_liters: { type: "number" } },
            required: [ :vessel_id, :volume_liters ]
          }
        },
        temporary_vessels: {
          type: "array",
          description: "Empty temporary vessels to receive total volume.",
          items: {
            type: "object",
            properties: { vessel_id: { type: "integer" }, volume_liters: { type: "number" } },
            required: [ :vessel_id, :volume_liters ]
          }
        },
        destination_vessels: {
          type: "array",
          description: "Source vessels treated as destinations (get wine back). Optional - if provided, allows customization of returned volume_liters and final_utilization per source vessel. Defaults to returning same amount each source gave. Always show destination vessel table in summaries with full vessel details.",
          items: {
            type: "object",
            properties: {
              vessel_id: { type: "integer", description: "ID of source vessel (treated as destination)" },
              volume_liters: { type: "number", description: "Custom returned volume to this source vessel (optional, defaults to what it gave)" },
              final_utilization: { type: "number", description: "Custom final utilization for this source vessel (optional, defaults to current - given_out + returned)" }
            },
            required: [ :vessel_id ]
          }
        },
        volume_loss: { type: "number" },
        future_state: { type: "string" },
        notes: { type: "string" }
      },
      required: [ :title, :description, :target_date, :wine_batch_id, :source_vessels, :temporary_vessels ]
    }
  )

  TOPPING_OFF_TRANSFER_WORK_ORDER_NAME = "create_topping_off_transfer_work_order"
  TOPPING_OFF_TRANSFER_WORK_ORDER = Assistant::Tool.new(
    name: TOPPING_OFF_TRANSFER_WORK_ORDER_NAME,
    description: "Creates a topping-off work order distributing evenly across destination vessels in the same batch. Always collect a Title; if not provided, suggest 'Topping off – [Vessels]'.",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE,
        wine_batch_id: Parameters::WINE_BATCH_ID,
        source_vessels: {
          type: "array",
          items: {
            type: "object",
            properties: { vessel_id: { type: "integer" }, volume_liters: { type: "number" } },
            required: [ :vessel_id, :volume_liters ]
          }
        },
        destination_vessels: {
          type: "array",
          description: "Destination vessels from the same wine batch (even distribution).",
          items: {
            type: "object",
            properties: { vessel_id: { type: "integer" }, final_utilization: { type: "number" } },
            required: [ :vessel_id ]
          }
        },
        volume_loss: { type: "number" },
        future_state: { type: "string" },
        notes: { type: "string" }
      },
      required: [ :title, :description, :target_date, :wine_batch_id, :source_vessels, :destination_vessels ]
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
        wine_batch_id: Parameters::WINE_BATCH_ID,
        required_measurements: Parameters::REQUIRED_MEASUREMENTS
      },
      required: [
        :title,
        :description,
        :target_date,
        :wine_batch_id,
        :required_measurements
      ]
    }
  )

  # Creates an additive work order
  ADDITIVE_WORK_ORDER_NAME = "create_additive_work_order"
  ADDITIVE_WORK_ORDER = Assistant::Tool.new(
    name: ADDITIVE_WORK_ORDER_NAME,
    description: "Creates a work order for adding one or more additives to a wine batch",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE,
        wine_batch_id: Parameters::WINE_BATCH_ID,
        additives: {
          type: "array",
          description: "List of additives to add",
          items: {
            type: "object",
            properties: {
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
              :additive_type,
              :additive_unit,
              :additive_amount
            ]
          }
        }
      },
      required: [
        :title,
        :description,
        :target_date,
        :wine_batch_id,
        :additives
      ]
    }
  )

  # Creates an sensory evaluation work order
  SENSORY_EVALUATION_WORK_ORDER_NAME = "create_sensory_evaluation_work_order"
  SENSORY_EVALUATION_WORK_ORDER = Assistant::Tool.new(
    name: SENSORY_EVALUATION_WORK_ORDER_NAME,
    description: "Creates a work order for adding sensory evaluation to a wine batch",
    parameters: {
      type: "object",
      properties: {
        title: Parameters::TITLE,
        description: Parameters::DESCRIPTION,
        target_date: Parameters::TARGET_DATE,
        wine_batch_id: Parameters::WINE_BATCH_ID,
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
        :wine_batch_id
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
        wine_batch_id: Parameters::WINE_BATCH_ID,
        measurement_type: Parameters::MEASUREMENT_TYPE,
        measurement_value: Parameters::MEASUREMENT_VALUE,
        measured_at: Parameters::MEASURED_AT
      },
      required: [
        :wine_batch_id,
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
        wine_batch_id: Parameters::WINE_BATCH_ID,
        evaluations: Parameters::EVALUATIONS,
        evaluated_at: Parameters::EVALUATED_AT
      },
      required: [
        :wine_batch_id,
        :evaluations
      ]
    }
  )

  WORK_ORDERS = [
    GENERIC_WORK_ORDER,
    TRANSFER_WORK_ORDER,
    DIRECT_TRANSFER_WORK_ORDER,
    RACK_AND_RETURN_TRANSFER_WORK_ORDER,
    TOPPING_OFF_TRANSFER_WORK_ORDER,
    MEASUREMENT_WORK_ORDER,
    ADDITIVE_WORK_ORDER,
    SENSORY_EVALUATION_WORK_ORDER,
    LOG_MEASUREMENT,
    LOG_SENSORY_EVALUATION
  ]

  # List of all available tools
  ALL = WORK_ORDERS + [
    # other tools
  ]

  # Return a hash with name and description for display purposes
  def self.human_friendly_tool_call(tool_call)
    # Ensure arguments is a hash and handle nil cases
    arguments = tool_call.arguments.is_a?(Hash) ? tool_call.arguments : {}
    description = arguments["description"] || "No description available"

    data = case tool_call.name
    when GENERIC_WORK_ORDER_NAME
      {
        name: "Create Generic Work Order",
        description: description
      }
    when TRANSFER_WORK_ORDER_NAME
      {
        name: "Create Transfer Work Order",
        description: description
      }
    when DIRECT_TRANSFER_WORK_ORDER_NAME
      {
        name: "Create Direct Transfer Work Order",
        description: description
      }
    when RACK_AND_RETURN_TRANSFER_WORK_ORDER_NAME
      {
        name: "Create Rack and Return Work Order",
        description: description
      }
    when TOPPING_OFF_TRANSFER_WORK_ORDER_NAME
      {
        name: "Create Topping Off Work Order",
        description: description
      }
    when MEASUREMENT_WORK_ORDER_NAME
      {
        name: "Create Measurement Work Order",
        description: description
      }
    when ADDITIVE_WORK_ORDER_NAME
      {
        name: "Create Additive Work Order",
        description: description
      }
    when SENSORY_EVALUATION_WORK_ORDER_NAME
      {
        name: "Create Sensory Evaluation Work Order",
        description: description
      }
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
    when Assistant::ToolsTeamProfile::UPDATE_FIELD_NAME
      {
        name: "Update Team Profile Field",
        description: "Update #{arguments['field_name']} in #{arguments['section_key']} section"
      }
    when Assistant::ToolsTeamProfile::UPDATE_SECTION_NAME
      field_count = arguments['field_updates']&.keys&.length || 0
      {
        name: "Update Team Profile Section",
        description: "Update #{field_count} fields in #{arguments['section_key']} section"
      }
    when Assistant::ToolsTeamProfile::ADD_TO_ARRAY_NAME
      {
        name: "Add to Team Profile",
        description: "Add '#{arguments['value']}' to #{arguments['field_name']} in #{arguments['section_key']} section"
      }
    when Assistant::ToolsTeamProfile::REMOVE_FROM_ARRAY_NAME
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

    data
  end

  def self.human_friendly_tool_call_result(tool_call_result)
    tool_name = tool_call_result.tool_call.name
    
    # Route Team Profile tools to their specialized formatter
    if tool_name.start_with?("update_team_profile") || tool_name.start_with?("add_to_team_profile") || tool_name.start_with?("remove_from_team_profile")
      return Assistant::ToolsTeamProfile.human_friendly_tool_call_result(tool_call_result)
    end
    
    data = Assistant::Tools.human_friendly_tool_call(tool_call_result.tool_call)
    if tool_call_result.error?
      data[:error] = tool_call_result.error
    elsif tool_call_result.data.is_a?(Hash) && tool_call_result.data[:id]
      # Handle both work order objects and work order IDs
      work_order_id = tool_call_result.data[:id].respond_to?(:id) ? tool_call_result.data[:id].id : tool_call_result.data[:id]
      data[:id] = work_order_id
    end

    data
  end
end
