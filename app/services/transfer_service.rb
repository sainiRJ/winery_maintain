class TransferService
  # Input parameters for creating a new transfer
  Input = Struct.new(
    :user,                 # [User] User performing the transfer
    :wine_batches,              # [Array<WineBatch>] All wine batches involved in transfer
    :source_vessels,            # [Array<Vessel>] Source vessels
    :destination_vessels,       # [Array<Vessel>] Target vessels for the transfer
    :temporary_vessels,         # [Array<Vessel>] Temporary vessels for rack and return transfers
    :new_wine_batch_state,      # [String] The new state of the wine batch (optional - if nil, uses current state)
    :input_liters,              # [Decimal] Volume going into the transfer
    :output_liters,             # [Decimal] Volume coming out of the transfer
    :volume_loss,               # [Decimal, nil] Optional volume loss (if not provided, calculated as input_liters - output_liters)
    :transferred_at,            # [DateTime, nil] When the transfer occurred
    :notes,                     # [String, nil] Optional general notes
    :work_order,                # [WorkOrder, nil] Optional work order to complete
    :press_juice,
    :free_run_juice,
    :transfer_type,
    :fill_strategy,
    :source_vessel_volumes,     # [Hash] {vessel_id => transfer_volume}
    :source_vessel_wine_batches, # [Hash] {vessel_id => wine_batch_id}
    :destination_vessel_volumes, # [Hash] {vessel_id => received_volume}
    :destination_vessel_final_utilization, # [Hash] {vessel_id => final_utilization}
    :destination_vessel_wine_batches, # [Hash] {vessel_id => wine_batch_id}
    :temporary_vessel_volumes,  # [Hash] {vessel_id => transfer_volume}
    :temporary_vessel_wine_batches, # [Hash] {vessel_id => wine_batch_id}
    keyword_init: true
  )

  # Result of transfer containing the new records
  Result = Struct.new(
    :transfer_event,  # [TransferEvent] The event recording the transfer details
    keyword_init: true
  )

  # Creates a new transfer record and moves wine batch to new vessels
  #
  # @param input [Input] Structured input parameters
  # @return [Result] Created transfer event
  # @raise [ArgumentError] If validation fails
  # @raise [ActiveRecord::RecordInvalid] If database validation fails
  def create_transfer(input)
    validate_user!(input.user, input.wine_batches.first.team)
    validate_source_vessels!(input.wine_batches.first.team, input.source_vessels)
    validate_source_vessel_volumes!(input.source_vessels, input.source_vessel_volumes)
    validate_destination_vessel_volumes!(input.destination_vessels, input.destination_vessel_volumes, input.destination_vessel_final_utilization)
    validate_destination_vessel_wine_batches!(input.destination_vessels, input.destination_vessel_wine_batches, input.wine_batches)
    validate_temporary_vessels!(input.wine_batches.first.team, input.temporary_vessels, input.temporary_vessel_volumes, input.temporary_vessel_wine_batches, input.wine_batches, input.transfer_type)
    # validate_wine_batch_volume_balance!(input.source_vessels, input.source_vessel_volumes, input.destination_vessels, input.destination_vessel_volumes, input.destination_vessel_wine_batches, input.temporary_vessels, input.temporary_vessel_volumes, input.temporary_vessel_wine_batches, input.transfer_type)
    validate_destination_vessels!(input.wine_batches.first.team, input.destination_vessels, input.new_wine_batch_state, input.transfer_type)
    validate_work_order!(input.work_order, input.wine_batches.first.team) if input.work_order
    if input.transfer_type != 'topping_off'
      validate_volume_calculation!(input)
    end
    
    total_source_volume = input.source_vessel_volumes.values.sum
    total_destination_volume = input.destination_vessel_volumes.values.sum

    if total_source_volume != input.input_liters
      raise ArgumentError, "Total source vessel volume (#{total_source_volume}L) does not match input_liters (#{input.input_liters}L)"
    end



    ApplicationRecord.transaction do
      transfer_event = create_direct_transfer_event(input)
      
      process_wine_batches(transfer_event, input)
      
      process_vessels(transfer_event, input)
      
      # Complete work order if provided
      if input.work_order.present?
        input.work_order.update!(
          status: "completed",
          completer: input.user
        )
      end

      Result.new(transfer_event: transfer_event)
    end
  end

  private

  def validate_user!(user, team)
    unless user.member_of?(team)
      raise ArgumentError, "User does not have permission to perform transfer for this team"
    end
  end

  # Validates vessels belong to team, are available, and have the correct capabilities
  def validate_destination_vessels!(team, destination_vessels, new_state, transfer_type)
    raise ArgumentError, "No destination vessels provided" if destination_vessels.blank?

    destination_vessels.each do |vessel|
      unless vessel.team_id == team.id
        raise ArgumentError, "Vessel #{vessel.name} belongs to a different team"
      end

      # For topping off transfers, vessels should already have wine batches
      # For other transfers, vessels should be empty
      if transfer_type == 'topping_off'
        unless vessel.current_wine_batch.present?
          raise ArgumentError, "Vessel #{vessel.name} must have a wine batch for topping off transfer"
        end
      elsif transfer_type == 'rack_and_return'
        unless vessel.current_wine_batch.present?
          raise ArgumentError, "Vessel #{vessel.name} must have a wine batch for rack and return transfer"
        end
      else
        if vessel.current_wine_batch.present?
          raise ArgumentError, "Vessel #{vessel.name} is already in use"
        end
      end
    end

    # Check vessel capabilities match the new state
    required_capability = case new_state
    when "pre_fermentation", "fermentation"
      :can_ferment
    when "aging"
      :can_age
    when "post_fermentation"
      :can_store
    else
      nil
    end

    if required_capability
      invalid_vessels = destination_vessels.reject { |v| v.send(required_capability) }
      if invalid_vessels.any?
        vessel_names = invalid_vessels.map(&:name).join(", ")
        raise ArgumentError, "All target vessels must support #{new_state}. Invalid vessels: #{vessel_names}"
      end
    end
  end

  def validate_work_order!(work_order, team)
    return unless work_order.present?

    unless work_order.team_id == team.id
      raise ArgumentError, "Work order belongs to a different team"
    end

    if work_order.status.in?(%w[completed cancelled])
      raise ArgumentError, "Work order is already #{work_order.status}"
    end
  end

  # Validates source vessels belong to team and have wine batches
  def validate_source_vessels!(team, source_vessels)
    raise ArgumentError, "No source vessels provided" if source_vessels.blank?

    source_vessels.each do |vessel|
      unless vessel.team_id == team.id
        raise ArgumentError, "Vessel #{vessel.name} belongs to a different team"
      end

      unless vessel.current_wine_batch.present?
        raise ArgumentError, "Vessel #{vessel.name} has no wine batch to transfer"
      end
    end
  end

  # Validates source vessel volumes for transfer
  def validate_source_vessel_volumes!(source_vessels, source_vessel_volumes)
    source_vessels.each do |vessel|
      transfer_volume = source_vessel_volumes[vessel.id.to_s] || 0
      
      if transfer_volume <= 0
        raise ArgumentError, "Transfer volume must be greater than 0 for vessel #{vessel.name}"
      end
      
      current_utilization = vessel.utilized_quantity_liters
      if current_utilization < transfer_volume
        raise ArgumentError, "Vessel #{vessel.name} has insufficient volume (has: #{current_utilization}L, requested: #{transfer_volume}L)"
      end
    end
  end

  # Validates destination vessel volumes and capacities
  def validate_destination_vessel_volumes!(destination_vessels, destination_vessel_volumes, destination_vessel_final_utilization)
    destination_vessels.each do |vessel|
      assigned_volume = destination_vessel_volumes[vessel.id.to_s] || 0
      final_utilization = destination_vessel_final_utilization[vessel.id.to_s] || 0
      
      if assigned_volume <= 0
        raise ArgumentError, "Destination vessel #{vessel.name} must have assigned volume greater than 0"
      end

      if destination_vessel_final_utilization.present? && final_utilization <= 0  
        raise ArgumentError, "Destination vessel #{vessel.name} must have final utilization greater than 0"
      end
      
      if assigned_volume > vessel.capacity_liters
        raise ArgumentError, "Destination vessel #{vessel.name} capacity (#{vessel.capacity_liters}L) is insufficient for assigned volume (#{assigned_volume}L)"
      end

      if final_utilization > vessel.capacity_liters
        raise ArgumentError, "Destination vessel #{vessel.name} final utilization (#{final_utilization}L) is greater than capacity (#{vessel.capacity_liters}L)"
      end
    end
  end

  # Validates destination vessel wine batch mappings
  def validate_destination_vessel_wine_batches!(destination_vessels, destination_vessel_wine_batches, wine_batches)
    destination_vessels.each do |vessel|
      wine_batch_id = destination_vessel_wine_batches[vessel.id.to_s]
      
      if wine_batch_id.blank?
        raise ArgumentError, "Destination vessel #{vessel.name} must have a wine batch assigned"
      end
      
      wine_batch = wine_batches.find { |wb| wb.id == wine_batch_id }
      if wine_batch.nil?
        raise ArgumentError, "Wine batch with ID #{wine_batch_id} not found in team wine batches"
      end
    end
  end

  # Validates temporary vessels for rack and return transfers
  def validate_temporary_vessels!(team, temporary_vessels, temporary_vessel_volumes, temporary_vessel_wine_batches, wine_batches, transfer_type)
    # Only validate temporary vessels for rack and return transfers
    return unless transfer_type == 'rack_and_return'
    
    # Temporary vessels are optional for rack and return transfers
    return if temporary_vessels.blank?
    
    temporary_vessels.each do |vessel|
      # Check vessel belongs to team
      unless vessel.team_id == team.id
        raise ArgumentError, "Temporary vessel #{vessel.name} belongs to a different team"
      end
      
      # Check vessel is available (not currently in use)
      if vessel.current_wine_batch.present?
        raise ArgumentError, "Temporary vessel #{vessel.name} is already in use"
      end
      
      # Check vessel has assigned volume
      assigned_volume = temporary_vessel_volumes[vessel.id.to_s] || 0
      if assigned_volume <= 0
        raise ArgumentError, "Temporary vessel #{vessel.name} must have assigned volume greater than 0"
      end
      
      # Check vessel capacity
      if assigned_volume > vessel.capacity_liters
        raise ArgumentError, "Temporary vessel #{vessel.name} capacity (#{vessel.capacity_liters}L) is insufficient for assigned volume (#{assigned_volume}L)"
      end
      
      # Check wine batch assignment
      wine_batch_id = temporary_vessel_wine_batches[vessel.id.to_s]
      if wine_batch_id.blank?
        raise ArgumentError, "Temporary vessel #{vessel.name} must have a wine batch assigned"
      end
      
      wine_batch = wine_batches.find { |wb| wb.id == wine_batch_id }
      if wine_batch.nil?
        raise ArgumentError, "Wine batch with ID #{wine_batch_id} not found in team wine batches"
      end
    end
  end

  def validate_wine_batch_volume_balance!(source_vessels, source_vessel_volumes, destination_vessels, destination_vessel_volumes, destination_vessel_wine_batches, temporary_vessels = [], temporary_vessel_volumes = {}, temporary_vessel_wine_batches = {}, transfer_type = nil)
    # Group source volumes by wine batch ID
    source_volumes_by_wine_batch = {}
    source_vessels.each do |vessel|
      wine_batch_id = vessel.current_wine_batch.id
      transfer_volume = source_vessel_volumes[vessel.id.to_s] || 0
      source_volumes_by_wine_batch[wine_batch_id] ||= 0
      source_volumes_by_wine_batch[wine_batch_id] += transfer_volume
    end
    
    # Group destination volumes by wine batch ID
    destination_volumes_by_wine_batch = {}
    destination_vessels.each do |vessel|
      wine_batch_id = destination_vessel_wine_batches[vessel.id.to_s]
      assigned_volume = destination_vessel_volumes[vessel.id.to_s] || 0
      destination_volumes_by_wine_batch[wine_batch_id] ||= 0
      destination_volumes_by_wine_batch[wine_batch_id] += assigned_volume
    end
    
    # Group temporary vessel volumes by wine batch ID (for rack and return transfers)
    temporary_volumes_by_wine_batch = {}
    if transfer_type == 'rack_and_return' && temporary_vessels.present? && temporary_vessel_volumes.present?
      temporary_vessels.each do |vessel|
        wine_batch_id = temporary_vessel_wine_batches[vessel.id.to_s]
        assigned_volume = temporary_vessel_volumes[vessel.id.to_s] || 0
        temporary_volumes_by_wine_batch[wine_batch_id] ||= 0
        temporary_volumes_by_wine_batch[wine_batch_id] += assigned_volume
      end
    end
    
    # For rack and return transfers, validate that destination volumes don't exceed source volumes
    if transfer_type == 'rack_and_return'
      all_destination_volumes = {}
      destination_volumes_by_wine_batch.each { |k, v| all_destination_volumes[k] = v }
      
      all_destination_volumes.each do |wine_batch_id, total_dest_volume|
        source_volume = source_volumes_by_wine_batch[wine_batch_id] || 0
        if total_dest_volume > source_volume
          raise ArgumentError, "Total destination volume (#{total_dest_volume}L) for wine batch #{wine_batch_id} exceeds source volume (#{source_volume}L)"
        end
      end
    else
      # For other transfer types, validate destination volumes don't exceed source volumes
      destination_volumes_by_wine_batch.each do |wine_batch_id, dest_volume|
        source_volume = source_volumes_by_wine_batch[wine_batch_id] || 0
        if dest_volume > source_volume
          raise ArgumentError, "Destination volume (#{dest_volume}L) for wine batch #{wine_batch_id} exceeds source volume (#{source_volume}L)"
        end
      end
    end
  end

  def validate_volume_calculation!(input)
    if input.input_liters != (input.volume_loss + input.output_liters)
      raise ArgumentError, "Input liters (#{input.input_liters}L) does not match volume loss (#{input.volume_loss}L) + output liters (#{input.output_liters}L)"
    end
  end

  def create_direct_transfer_event(input)
    output_liters = if input.transfer_type == 'topping_off'
      total_destination_volume = input.destination_vessel_volumes.values.sum
      total_current_utilization = input.destination_vessels.sum { |v| v.utilized_quantity_liters || 0 }
      total_destination_volume - total_current_utilization
    else
      input.output_liters
    end

    # Get primary wine batch from first source vessel
    primary_wine_batch = input.source_vessels.first&.current_wine_batch
    old_state = primary_wine_batch&.state
    new_state = input.new_wine_batch_state.presence || old_state

    TransferEvent.create!(
      user: input.user,
      wine_batch: primary_wine_batch,
      old_wine_batch_state: old_state,
      new_wine_batch_state: new_state,
      input_liters: input.input_liters,
      output_liters: input.output_liters,
      volume_loss: input.volume_loss,
      notes: input.notes,
      press_juice: input.press_juice,
      free_run_juice: input.free_run_juice,
      transferred_at: input.transferred_at || Time.current,
      transfer_type: input.transfer_type || 'direct',
      fill_strategy: input.fill_strategy || 'sequential'
    )
  end

  def process_wine_batches(transfer_event, input)
    wine_batch_volume_changes = {}
    
    # Calculate volume changes from source vessels
    input.source_vessels.each do |vessel|
      wine_batch = vessel.current_wine_batch
      transfer_volume = input.source_vessel_volumes[vessel.id.to_s] || 0
      wine_batch_volume_changes[wine_batch.id] ||= 0
      wine_batch_volume_changes[wine_batch.id] -= transfer_volume
    end
    
    # Calculate volume changes from destination vessels
    # For all transfer types, assigned_volume represents the volume being transferred TO the vessel
    input.destination_vessels.each do |vessel|
      wine_batch_id = input.destination_vessel_wine_batches[vessel.id.to_s]
      wine_batch = input.wine_batches.find { |wb| wb.id == wine_batch_id }
      assigned_volume = input.destination_vessel_volumes[vessel.id.to_s] || 0
      
      wine_batch_volume_changes[wine_batch.id] ||= 0
      # Simply add the transferred volume (don't subtract current_utilization)
      wine_batch_volume_changes[wine_batch.id] += assigned_volume
    end
    
    
    # Get source wine batch IDs (wine batches being transferred FROM)
    source_wine_batch_ids = input.source_vessels.map { |v| v.current_wine_batch.id }.uniq
    
    # Update wine batches
    input.wine_batches.each do |wine_batch|
      volume_change = wine_batch_volume_changes[wine_batch.id] || 0
      new_volume = wine_batch.current_volume_liters + volume_change
      
      if source_wine_batch_ids.include?(wine_batch.id)
        new_state = input.new_wine_batch_state.presence || wine_batch.state 
        transfer_event.transfer_event_wine_batches.create!(
          wine_batch: wine_batch,
          old_state: wine_batch.state,
          new_state: new_state
        )
        
        wine_batch.update!(
          state: new_state,
          current_volume_liters: new_volume
        )
      else
        wine_batch.update!(
          current_volume_liters: new_volume
        )
      end
    end
  end

  def process_vessels(transfer_event, input)
    input.source_vessels.each do |vessel|
      transfer_volume = input.source_vessel_volumes[vessel.id.to_s] || 0
      wine_batch_id = input.source_vessel_wine_batches[vessel.id.to_s]
      
      current_utilization = vessel.utilized_quantity_liters
      new_utilization = current_utilization - transfer_volume
        
        if new_utilization <= 0
          vessel.update!(current_wine_batch: nil, current_utilization_liters: 0)
          if vessel.intake_event_vessels.any?
            vessel.intake_event_vessels.update_all(utilized_quantity_liters: 0)
          end
        else
          vessel.update!(current_utilization_liters: new_utilization)
          if vessel.intake_event_vessels.any?
            vessel.intake_event_vessels.update_all(utilized_quantity_liters: new_utilization)
          end
        end
      
      puts "wine batch id: #{wine_batch_id}"
      transfer_event.transfer_event_vessels.create!(
        vessel: vessel,
        role: "source",
        transfer_volume_liters: transfer_volume,
        wine_batch_id: wine_batch_id
      )
    end
    
   
    # Process destination vessels
    input.destination_vessels.each do |vessel|
      assigned_volume = input.destination_vessel_volumes[vessel.id.to_s] || 0
      wine_batch_id = input.destination_vessel_wine_batches[vessel.id.to_s]
      wine_batch = input.wine_batches.find { |wb| wb.id == wine_batch_id }
      final_utilization = input.destination_vessel_final_utilization[vessel.id.to_s] || 0

      if input.transfer_type == 'topping_off'
        # For topping_off, just update the utilization (wine batch stays the same)
        vessel.update!(current_utilization_liters: final_utilization)
        if vessel.intake_event_vessels.any?
          vessel.intake_event_vessels.update_all(utilized_quantity_liters: final_utilization)
        end
      else
        # For rack_and_return transfers, reload the vessel to avoid stale object issues
        if input.transfer_type == 'rack_and_return'
          vessel.reload
        end        
        # For other transfers, replace the wine batch and volume
        transfer_utilization = assigned_volume
             
        vessel.update!(
          current_wine_batch: wine_batch,
          current_utilization_liters: final_utilization
        )     
        if vessel.intake_event_vessels.any?
          vessel.intake_event_vessels.update_all(utilized_quantity_liters: final_utilization)
        end 
      end


      
      transfer_event.transfer_event_vessels.create!(
        vessel: vessel,
        role: "destination",
        transfer_volume_liters: assigned_volume,
        wine_batch_id: wine_batch_id
      )
    end
    if input.transfer_type == 'rack_and_return'
      input.temporary_vessels.each do |vessel|
        
        assigned_volume = input.temporary_vessel_volumes[vessel.id.to_s] || 0
        wine_batch_id = input.temporary_vessel_wine_batches[vessel.id.to_s]
        wine_batch = input.wine_batches.find { |wb| wb.id == wine_batch_id }
        
        
        transfer_event.transfer_event_vessels.create!(
          vessel: vessel,
          role: "temporary",
          transfer_volume_liters: assigned_volume,
          wine_batch_id: wine_batch_id
        )
      end
    end
  end
end
