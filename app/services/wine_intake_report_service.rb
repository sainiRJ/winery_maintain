class WineIntakeReportService
  # Generates team data for wine intake assistant
  # @param team [Team] Team to get vessels and vineyard blocks from
  # @return [String] Team data report
  def self.generate(team, intake_data = nil)
    new(team, intake_data).generate
  end

  def initialize(team, intake_data = nil)
    @team = team
    @intake_data = intake_data
  end

  def generate
    lines = []
    lines.concat(team_profile_information)
    lines.concat(vineyard_blocks_information)
    lines.concat(available_vessels_information)
    
    # Add user's intake data if provided
    if @intake_data.present?
      lines.concat(user_intake_data_information)
    end
    
    lines.join("\n")
  end

  private

  def team_profile_information
    lines = []
    lines << "TEAM PROFILE"
    lines << "------------"

    return ["No team profile available"] unless @team.present?

    # Get team profile context (same as other assistants)
    team_context = TeamProfileContextService.new(@team).generate_context
    
    if team_context.present?
      lines << team_context
    else
      lines << "No team profile data available"
    end

    lines << ""
    lines
  end

  def vineyard_blocks_information
    lines = []
    lines << "VINEYARD BLOCKS"
    lines << "---------------"

    return ["No vineyard blocks available"] unless @team.present?

    vineyard_blocks = @team.vineyard_blocks
    
    if vineyard_blocks.empty?
      lines << "No vineyard blocks found"
    else
      vineyard_blocks.each do |block|
        block_info = "#{block.name}: #{block.variety}"
        block_info += " (#{block.grower})" if block.grower.present?
        block_info += " - #{block.sub_ava}" if block.sub_ava.present?
        
        # Add additional details if available
        details = []
        details << "Soil: #{block.soil_type}" if block.soil_type.present?
        details << "Spacing: #{block.vine_spacing}" if block.vine_spacing.present?
        details << "Age: #{block.vineyard_age}" if block.vineyard_age.present?
        details << "Clone: #{block.vine_clone}" if block.vine_clone.present?
        
        lines << "  - #{block_info}"
        if details.any?
          lines << "    #{details.join(', ')}"
        end
      end
    end

    lines << ""
    lines
  end

  def available_vessels_information
    lines = []
    lines << "AVAILABLE VESSELS"
    lines << "----------------"

    return ["No team available"] unless @team.present?

    vessels = @team.vessels.includes(:current_wine_batch).where(current_wine_batch: nil)
    
    if vessels.empty?
      lines << "No available vessels"
    else
      vessels.each do |vessel|
        capabilities = []
        capabilities << "ferment" if vessel.can_ferment?
        capabilities << "age" if vessel.can_age?
        capabilities << "blend" if vessel.can_blend?
        capabilities << "store" if vessel.can_store?
        
        vessel_info = "#{vessel.name}: #{vessel.capacity_liters}L #{vessel.vessel_type}"
        vessel_info += " (#{capabilities.join(', ')})" if capabilities.any?
        vessel_info += " - #{vessel.location}" if vessel.location.present?
        
        lines << "  - #{vessel_info}"
        
        # Add vessel properties if available
        if vessel.properties.present? && vessel.properties.any?
          properties = vessel.properties.map { |k, v| "#{k}: #{v}" }.join(', ')
          lines << "    Properties: #{properties}"
        end
        
        # Add additional notes if available
        if vessel.additional_notes.present?
          lines << "    Notes: #{vessel.additional_notes}"
        end
      end
    end

    lines << ""
    lines
  end

  def user_intake_data_information
    lines = []
    lines << "USER INTAKE DATA"
    lines << "----------------"
    
    lines << "Batch: #{@intake_data[:batch_name]}" if @intake_data[:batch_name]
    lines << "Vintage: #{@intake_data[:vintage_year]}" if @intake_data[:vintage_year]
    lines << "State: #{@intake_data[:state]}" if @intake_data[:state]
    lines << "Grape quantity: #{@intake_data[:total_grape_quantity]} kg" if @intake_data[:total_grape_quantity]
    lines << "Intake date: #{@intake_data[:intake_at]}" if @intake_data[:intake_at]
    
    # Juice quantities
    if @intake_data[:total_juice_quantity]
      lines << "Total juice quantity: #{@intake_data[:total_juice_quantity]} L"
    end
    if @intake_data[:pressed_juice_quantity]
      lines << "Pressed juice quantity: #{@intake_data[:pressed_juice_quantity]} L"
    end
    if @intake_data[:free_run_juice_quantity]
      lines << "Free run juice quantity: #{@intake_data[:free_run_juice_quantity]} L"
    end
    
    if @intake_data[:vineyard_blocks].present?
      lines << "Selected vineyard blocks:"
      @intake_data[:vineyard_blocks].each do |block_data|
        # Get vineyard block details from ID
        vineyard_block = @team.vineyard_blocks.find_by(id: block_data[:vineyard_block_id])
        if vineyard_block
          block_info = "#{vineyard_block.name} (#{vineyard_block.variety})"
          block_info += " - #{block_data[:percentage_quantity]}%" if block_data[:percentage_quantity]
          block_info += " - Berry: #{block_data[:berry_weight]}g, Cluster: #{block_data[:cluster_weight]}g" if block_data[:berry_weight] && block_data[:cluster_weight]
          block_info += " - Condition: #{block_data[:fruit_condition]}" if block_data[:fruit_condition]
          lines << "  - #{block_info}"
        else
          lines << "  - Unknown vineyard block (ID: #{block_data[:vineyard_block_id]})"
        end
      end
    end
    
    if @intake_data[:wine_profile_id]
      wine_profile = @team.wine_profiles.find_by(id: @intake_data[:wine_profile_id])
      lines << "Wine profile: #{wine_profile&.name}" if wine_profile
    end
    
    lines << ""
    lines
  end
end
