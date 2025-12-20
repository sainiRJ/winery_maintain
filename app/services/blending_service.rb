# Service for combining multiple wine batches into a new blended batch.
#
# This service manages the complex process of blending multiple source wine batches
# into a single new batch, handling vessel reassignment and maintaining volume
# traceability.
class BlendingService
  # Input parameters for creating a new blend
  Input = Struct.new(
    :team,                           # [Team] Team this blend belongs to
    :user,                           # [User] User performing the blend
    :source_batches,                 # [Array<WineBatch>] Source batches to blend
    :source_volumes,                 # [Array<Decimal>] Volume from each source in liters
    :source_vessels,                 # [Array<Vessel>] Source vessels with blend amounts
    :source_vessel_blend_amounts,    # [Hash<Integer, Float>] Map of vessel_id => blend_amount_liters
    :destination_vessels,            # [Array<Vessel>] Target vessels for blended wine
    :destination_vessel_blend_amounts, # [Hash<Integer, Float>] Map of vessel_id => blend_amount_liters
    :name,                           # [String] Name for the new batch
    :vintage,                        # [String, nil] Vintage year for the blend
    :wine_profile_id,               # [Integer, nil] Wine profile ID for the new batch
    :state,                          # [String] State for the new batch (default: post_fermentation)
    :target_volume_liters,           # [Decimal] Target volume for the blend
    :notes,                          # [String, nil] Optional notes about the blend
    :blended_at,                     # [DateTime, nil] When the blend occurred
    :work_order,                     # [WorkOrder, nil] Optional work order to complete
    keyword_init: true
  )

  # Result of blending containing the new records
  Result = Struct.new(
    :blending_event,     # [BlendingEvent] The event recording the blend details
    :wine_batch,         # [WineBatch] The newly created blended batch
    keyword_init: true
  )

  # Creates a new blended wine batch from multiple source batches
  #
  # @param input [Input] Structured input parameters
  # @return [Result] Created blending event and wine batch
  # @raise [ArgumentError] If validation fails
  # @raise [ActiveRecord::RecordInvalid] If database validation fails
  def create_blend(input)
    if input.name.blank?
      raise ArgumentError, "Name is required"
    end

    validate_user!(input.user, input.team)
    validate_vessels!(input.team, input.destination_vessels)
    validate_batches!(input.team, input.source_batches)
    
    # Use target_volume_liters if provided, otherwise sum source volumes
    total_volume = if input.target_volume_liters.present?
      if input.target_volume_liters <= 0
        raise ArgumentError, "Target volume must be greater than 0"
      end
      input.target_volume_liters
    elsif input.source_volumes.present?
      input.source_volumes.sum
    elsif input.source_vessel_blend_amounts.present?
      input.source_vessel_blend_amounts.values.sum(&:to_f)
    else
      raise ArgumentError, "Either target_volume_liters, source_volumes, or source_vessel_blend_amounts must be provided"
    end
    
    # Ensure total_volume is > 0
    if total_volume <= 0
      raise ArgumentError, "Total blend volume must be greater than 0"
    end
    
    # Validate volumes if using old format
    if input.source_volumes.present?
      validate_volumes!(input.source_batches, input.source_volumes)
    end
    
    # Validate vessel amounts if using new format
    if input.source_vessels.present? && input.source_vessel_blend_amounts.present?
      validate_vessel_amounts!(input.source_vessels, input.source_vessel_blend_amounts)
    end
    
    validate_work_order!(input.work_order, input.team) if input.work_order

    ApplicationRecord.transaction do
      # Create the new blended batch
      wine_batch_attrs = {
        name: input.name,
        state: input.state || "post_fermentation",
        current_volume_liters: total_volume
      }
      wine_batch_attrs[:wine_profile_id] = input.wine_profile_id if input.wine_profile_id.present?
      
      wine_batch = input.team.wine_batches.create!(wine_batch_attrs)

      # Create intake event for the new blended batch
      vintage_year = if input.vintage.present?
        input.vintage.to_i
      else
        Time.current.year
      end
      
      IntakeEvent.create!(
        user: input.user,
        wine_batch: wine_batch,
        vintage_year: vintage_year,
        intake_at: input.blended_at || Time.current,
        quantity_kg: 0, # Blends don't have grape weight
        total_juice_quantity: total_volume,
        free_run_juice_quantity: 0,
        vineyard_block: nil # Blends don't have a single vineyard block source
      )

      # Create the blending event
      blending_event = BlendingEvent.create!(
        user: input.user,
        wine_batch: wine_batch,
        output_liters: total_volume,
        blended_at: input.blended_at || Time.current,
        notes: input.notes
      )

      # Record source batch contributions
      if input.source_volumes.present?
        # Old format: use source_batches and source_volumes
        input.source_batches.zip(input.source_volumes).each do |batch, volume|
          blending_event.blending_event_batches.create!(
            wine_batch: batch,
            source_volume_liters: volume
          )
        end
      else
        # New format: calculate volumes from vessel blend amounts grouped by batch
        batch_volumes = calculate_batch_volumes_from_vessels(input.source_vessels, input.source_vessel_blend_amounts)
        batch_volumes.each do |batch, volume|
          blending_event.blending_event_batches.create!(
            wine_batch: batch,
            source_volume_liters: volume
          )
        end
      end

      # Update source vessels - remove blend amounts from source vessels
      if input.source_vessels.present? && input.source_vessel_blend_amounts.present?
        input.source_vessels.each do |vessel|
          blend_amount = input.source_vessel_blend_amounts[vessel.id] || input.source_vessel_blend_amounts[vessel.id.to_s]
          next unless blend_amount.present?
          
          blend_amount = blend_amount.to_f
          current_utilization = vessel.current_utilization_liters || 0
          new_utilization = [current_utilization - blend_amount, 0].max

          # Update vessel utilization
          vessel.update!(current_utilization_liters: new_utilization)

          # If vessel becomes empty, clear wine batch association
          if new_utilization <= 0.01
            vessel.update!(current_wine_batch_id: nil)
          end
        end
      end

      # Mark source batches as blended, clear their vessels, and zero volume
      input.source_batches.each do |batch|
        # Only clear vessels that are now empty (if using new format)
        if input.source_vessels.present?
          batch.current_vessels.where("current_utilization_liters IS NULL OR current_utilization_liters <= 0.01").update_all(current_wine_batch_id: nil)
        else
          batch.current_vessels.update_all(current_wine_batch_id: nil)
        end
        
        # Calculate volume from remaining vessels' utilization
        # Reload association to get updated vessels after clearing empty ones
        batch.reload
        remaining_volume = batch.current_vessels.sum { |v| v.current_utilization_liters || 0 }
        
        batch.update!(
          current_volume_liters: remaining_volume
        )
      end

      # Assign destination vessels to new batch
      input.destination_vessels.each do |vessel|
        vessel.update!(current_wine_batch: wine_batch)
        
        # Set utilization based on blend amount if provided
        if input.destination_vessel_blend_amounts.present?
          blend_amount = input.destination_vessel_blend_amounts[vessel.id] || input.destination_vessel_blend_amounts[vessel.id.to_s]
          if blend_amount.present?
            vessel.update!(current_utilization_liters: blend_amount.to_f)
          end
        end
      end

      # Complete the work order if provided
      if input.work_order.present?
        input.work_order.update!(
          status: "completed",
          completer: input.user
        )
      end

      Result.new(
        blending_event: blending_event,
        wine_batch: wine_batch
      )
    end
  end

  private

  def validate_user!(user, team)
    unless user.member_of?(team)
      raise ArgumentError, "User does not have permission to perform blending for this team"
    end
  end

  def validate_vessels!(team, vessels)
    raise ArgumentError, "No destination vessels provided" if vessels.blank?

    vessels.each do |vessel|
      unless vessel.team_id == team.id
        raise ArgumentError, "Vessel #{vessel.name} belongs to a different team"
      end

      if vessel.current_wine_batch.present?
        raise ArgumentError, "Vessel #{vessel.name} is already in use"
      end
    end
  end

  def validate_batches!(team, batches)
    raise ArgumentError, "At least two source batches required" if batches.length < 2

    batches.each do |batch|
      unless batch.team_id == team.id
        raise ArgumentError, "Wine batch #{batch.name} belongs to a different team"
      end

      if batch.terminal_state?
        raise ArgumentError, "Wine batch #{batch.name} is in terminal state (#{batch.state})"
      end

      # if batch.wine_profile.present?
      #   raise ArgumentError, "Wine batch #{batch.name} has an attached profile"
      # end

      if batch.current_vessels.empty?
        raise ArgumentError, "Wine batch #{batch.name} has no source vessels"
      end
    end
  end

  def validate_volumes!(batches, volumes)
    raise ArgumentError, "Volume required for each source batch" if volumes.blank?

    volumes.each do |volume|
      if volume <= 0
        raise ArgumentError, "Invalid volume: #{volume}. Must be greater than 0"
      end
    end

    total_source_batches_volume = batches.sum(&:current_volume_liters)
    total_new_batch_volume = volumes.sum

    if total_new_batch_volume > total_source_batches_volume
      raise ArgumentError, "Total new batch volume (#{total_new_batch_volume}) is greater than total source batch volume (#{total_source_batches_volume})"
    end
  end

  def validate_work_order!(work_order, team)
    return unless work_order.present?

    unless work_order.team_id == team.id
      raise ArgumentError, "Work order belongs to a different team"
    end

    if work_order.completed? || work_order.cancelled?
      raise ArgumentError, "Work order is already completed or cancelled"
    end
  end

  def validate_vessel_amounts!(vessels, vessel_blend_amounts)
    vessels.each do |vessel|
      blend_amount = vessel_blend_amounts[vessel.id] || vessel_blend_amounts[vessel.id.to_s]
      next unless blend_amount.present?
      
      blend_amount = blend_amount.to_f
      current_utilization = vessel.current_utilization_liters || 0
      
      if blend_amount <= 0
        raise ArgumentError, "Invalid blend amount for vessel #{vessel.name}: #{blend_amount}. Must be greater than 0"
      end
      
      if blend_amount > current_utilization
        raise ArgumentError, "Blend amount (#{blend_amount}L) exceeds available volume (#{current_utilization}L) for vessel #{vessel.name}"
      end
    end
  end

  def calculate_batch_volumes_from_vessels(source_vessels, source_vessel_blend_amounts)
    batch_volumes = Hash.new(0)
    
    source_vessels.each do |vessel|
      blend_amount = source_vessel_blend_amounts[vessel.id] || source_vessel_blend_amounts[vessel.id.to_s]
      next unless blend_amount.present? && vessel.current_wine_batch.present?
      
      batch = vessel.current_wine_batch
      batch_volumes[batch] += blend_amount.to_f
    end
    
    batch_volumes
  end
end
