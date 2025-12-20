# Collection of predefined tools
module Assistant::ToolsVessel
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
  end

  # Creates a VesselMaintenanceWorkOrder
  VESSEL_MAINTENANCE_WORK_ORDER_NAME = "vessel_maintenance_work_order"
  VESSEL_MAINTENANCE_WORK_ORDER = Assistant::Tool.new(
    name: VESSEL_MAINTENANCE_WORK_ORDER_NAME,
    description: "Creates a vessel maintenance work order without associating it with any specific resource",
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

  WORK_ORDERS = [
    VESSEL_MAINTENANCE_WORK_ORDER
  ]


  # List of all available tools
  ALL = WORK_ORDERS + [
    # other tools
  ]

  # Return a hash with name and description for display purposes
  def self.human_friendly_tool_call(tool_call, order = {})
    # Ensure arguments is a hash and handle nil cases
    arguments = tool_call.arguments.is_a?(Hash) ? tool_call.arguments : {}
    description = arguments["description"] || "No description available"

    data = case tool_call.name
    when VESSEL_MAINTENANCE_WORK_ORDER_NAME
      result = {
        name: "Create vessel maintenance Work Order",
        description: description
      }
      result[:id] = order[:id] if order[:id].present?
      result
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
    
    data = Assistant::ToolsVessel.human_friendly_tool_call(tool_call_result.tool_call)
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
