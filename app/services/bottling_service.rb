# Service for bottling wine batches into discrete lots.
#
# This represents the final step in the wine production process, where
# wine from a batch is bottled into multiple bottles, creating a traceable
# bottling lot.
class BottlingService
  # Input parameters for creating a new bottling lot
  Input = Struct.new(
    :wine_batch_ids,        # [Array<Integer>] IDs of wine batches to bottle
    :vessel_data,           # [Array<Hash>] Vessel selection and volumes
    :container_data,        # [Array<Hash>] Container specifications
    :name,                  # [String, nil] Optional custom name for the bottling lot
    :wine_profile,          # [WineProfile, nil] Optional profile (overrides batch profile)
    :user,                  # [User] User performing the bottling
    :bottled_at,            # [DateTime, nil] When the bottling occurred
    :work_order,            # [WorkOrder, nil] Optional work order to complete
    :volume_loss,           # [Float, nil] Volume lost (waste/evaporation) during bottling
    :notes,                 # [String, nil] Optional notes about the bottling
    keyword_init: true
  )

  # Result of bottling containing the new records
  Result = Struct.new(
    :bottling_event,  # [BottlingEvent] The created bottling event
    :bottling_lot,    # [BottlingLot] The created bottling lot
    keyword_init: true
  )

  # Creates a new bottling lot from wine batches
  #
  # @param input [Input] Structured input parameters
  # @return [Result] Created bottling lot and bottling event
  # @raise [ActiveRecord::RecordInvalid] If validation fails
  def create_bottling(input)
    validate_input!(input)

    ApplicationRecord.transaction do
  
      # Ensure vessel_data uses symbol keys
      vessel_data = input.vessel_data.map do |v|
        v.is_a?(Hash) ? v.deep_symbolize_keys : v
      end
      
      bottling_event_attributes = {
        user: input.user,
        bottled_at: input.bottled_at || Time.current,
        volume_loss: input.volume_loss || 0,
        notes: input.notes
      }
      
      primary_wine_batch = WineBatch.find(input.wine_batch_ids.first)
      total_volume = input.container_data.sum { |c| c[:total_volume_liters] }
      
      primary_container = input.container_data.first 
      primary_capacity_ml = case normalize_size_unit(primary_container[:size_unit])
                           when 'ml'
                             primary_container[:size].to_i
                           when 'l'
                             (primary_container[:size] * 1000).to_i
                           end
      
      wine_profile = input.wine_profile || primary_wine_batch.wine_profile
      
      if wine_profile.present? && wine_profile.team != primary_wine_batch.team
        raise ArgumentError, "Wine profile belongs to different team"
      end
      
      # Ensure name is unique within the team
      unique_name = input.name
      if unique_name.present?
        # If a name is provided, ensure it's unique
        base_name = unique_name
        counter = 1
        while BottlingLot.where(team: primary_wine_batch.team, name: unique_name).exists?
          counter += 1
          unique_name = "#{base_name} (#{counter})"
        end
      else
        # If no name provided, generate a default name
        bottled_at = input.bottled_at || Time.current
        batch_names = input.wine_batch_ids.map { |id| WineBatch.find(id).name }.join(', ')
        unique_name = "#{batch_names} Bottling Event #{bottled_at.strftime('%m/%d/%Y')}"
        
        # Make it unique if needed
        base_name = unique_name
        counter = 1
        while BottlingLot.where(team: primary_wine_batch.team, name: unique_name).exists?
          counter += 1
          unique_name = "#{base_name} (#{counter})"
        end
      end
      
      bottling_lot_attributes = {
        team: primary_wine_batch.team,
        name: unique_name,
        wine_profile: wine_profile,
        bottle_capacity_ml: primary_capacity_ml,
        bottle_count: input.container_data.sum { |c| c[:quantity] }
      }
      
      bottling_lot = BottlingLot.create!(bottling_lot_attributes)
      
      bottling_event_attributes[:bottling_lot_id] = bottling_lot.id
      
      bottling_event = BottlingEvent.create!(bottling_event_attributes)

        input.wine_batch_ids.each do |batch_id|
          wine_batch = WineBatch.find(batch_id)
          validate_wine_batch!(wine_batch, input.user)
          bottling_event.bottling_event_wine_batches.create!(wine_batch: wine_batch)
        end

      vessel_data.each do |vessel_info|
        # Handle both symbol and string keys
        vessel_id = vessel_info[:vessel_id] || vessel_info["vessel_id"]
        batch_id = vessel_info[:wine_batch_id] || vessel_info["wine_batch_id"]
        volume = vessel_info[:bottling_volume_liters] || vessel_info["bottling_volume_liters"]
        
        vessel = Vessel.find(vessel_id)
        wine_batch = WineBatch.find(batch_id)
        
        bottling_event.bottling_event_vessels.create!(
          vessel: vessel,
          wine_batch: wine_batch,
          bottling_volume_liters: volume.to_d
        )
        
        new_utilization = vessel.current_utilization_liters - volume.to_d
        
        # If vessel is empty after bottling, clear the wine batch association
        if new_utilization <= 0
          vessel.update!(current_utilization_liters: 0, current_wine_batch_id: nil)
        else
          vessel.update!(current_utilization_liters: new_utilization)
        end
      end

      input.container_data.each do |container_info|
        bottling_event.bottling_containers.create!(
          wine_batch_id: container_info[:wine_batch_id],
          container_type: container_info[:container_type],
          size: container_info[:size],
          size_unit: container_info[:size_unit],
          total_volume_liters: container_info[:total_volume_liters],
          volume_unit: container_info[:volume_unit],
          quantity: container_info[:quantity]
        )
      end

      # Calculate total bottled volume per wine batch and update accordingly
      bottled_volumes_by_batch = vessel_data.group_by { |v| v[:wine_batch_id] }
        .transform_values { |vessels| vessels.sum { |v| v[:bottling_volume_liters].to_d } }
      
      # Load batches directly by IDs to avoid stale association caches
      all_batches = WineBatch.where(id: bottled_volumes_by_batch.keys)
      
      all_batches.each do |batch|
        bottled_volume = bottled_volumes_by_batch[batch.id] || 0
        
        # Update total_juice_quantity in intake_event
        # The IntakeEvent callback will automatically sync current_volume_liters
        if batch.intake_event.present?
          current_juice = batch.intake_event.total_juice_quantity || 0
          new_juice_quantity = current_juice - bottled_volume
          new_juice_quantity = 0 if new_juice_quantity < 0
          batch.intake_event.update!(total_juice_quantity: new_juice_quantity)
        end
        
        # Set to bottled state only if all volume has been bottled
        if batch.current_volume_liters <= 0
          batch.update!(state: :bottled, current_volume_liters: 0)
        end
      end

      # Complete work order if provided
      if input.work_order.present?
        input.work_order.update!(
          status: "completed",
          completer: input.user
        )
      end

      Result.new(bottling_event: bottling_event, bottling_lot: bottling_lot)
    end
  end

  private

  def validate_input!(input)
    raise ArgumentError, "At least one wine batch must be selected" if input.wine_batch_ids.empty?
    raise ArgumentError, "At least one vessel must be selected" if input.vessel_data.empty?
    raise ArgumentError, "At least one container must be defined" if input.container_data.empty?
  end

  def validate_wine_batch!(wine_batch, user)
    unless user.member_of?(wine_batch.team)
      raise ArgumentError, "User does not have permission for wine batch #{wine_batch.name}"
    end
    
    if wine_batch.terminal_state?
      raise ArgumentError, "Cannot bottle wine batch in terminal state (#{wine_batch.state})"
    end
  end

  # --- Unit normalization helpers ---
  def normalize_size_unit(value)
    return nil unless value.present?
    unit = value.to_s.strip.downcase
    return "ml" if %w[ml milliliter milliliters].include?(unit)
    return "l" if %w[l liter liters litre litres].include?(unit)
    unit
  end

  def validate_user!(user, team)
    unless user.member_of?(team)
      raise ArgumentError, "User does not have permission to perform bottling for this team"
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
end
