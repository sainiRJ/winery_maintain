# Service for splitting a single wine batch into multiple new batches.
#
# This service manages the complex process of dividing a source wine batch
# into multiple new batches, handling vessel reassignment, and maintaining
# complete traceability.
class WineBatchSplitService
  # Input parameters for creating a split
  Input = Struct.new(
    :team,                      # [Team] Team this split belongs to
    :user,                      # [User] User performing the split
    :source_wine_batch,         # [WineBatch] Source batch to split
    :split_batches_data,        # [Array<Hash>] Array of {name: String, volume_liters: Decimal, vessel_ids: Array<Integer>}
    :split_at,                  # [DateTime, nil] When the split occurred (defaults to current time)
    :new_state,                 # [String, nil] Optional new state for source batch
    :reason,                    # [String, nil] Optional reason for splitting
    :volume_loss,               # [Decimal, nil] Optional volume loss during split
    keyword_init: true
  )

  # Result of splitting containing the new records
  Result = Struct.new(
    :wine_batch_split,          # [WineBatchSplit] The event recording the split details
    :wine_batches,              # [Array<WineBatch>] The newly created split batches
    keyword_init: true
  )

  # Creates new wine batches from splitting a source batch
  #
  # @param input [Input] Structured input parameters
  # @return [Result] Created split event and wine batches
  # @raise [ArgumentError] If validation fails
  # @raise [ActiveRecord::RecordInvalid] If database validation fails
  def create_split(input)
    validate_user!(input.user, input.team)
    validate_source_batch!(input.team, input.source_wine_batch)
    validate_split_batches_data!(input.source_wine_batch, input.split_batches_data)
    validate_vessels!(input.team, input.source_wine_batch, input.split_batches_data)

    split_at = input.split_at || Time.current
    new_state = input.new_state.presence || input.source_wine_batch.state

    # Calculate total volume being split
    total_split_volume = input.split_batches_data.sum { |data| data[:volume_liters].to_d }

    ApplicationRecord.transaction do
      # Create new wine batches for each split
      created_batches = input.split_batches_data.map do |split_data|
        create_split_batch(
          input.team,
          input.source_wine_batch,
          split_data[:name],
          split_data[:volume_liters].to_d,
          split_data[:vessel_ids] || [],
          split_at,
          new_state,
          input.user
        )
      end

      # Create the split event
      wine_batch_split = WineBatchSplit.create!(
        source_wine_batch: input.source_wine_batch,
        user: input.user,
        split_at: split_at,
        new_state: new_state,
        reason: input.reason,
        total_volume_liters: total_split_volume,
        volume_loss: input.volume_loss
      )

      # Create join records for each split batch
      created_batches.each_with_index do |batch, index|
        split_data = input.split_batches_data[index]
        wine_batch_split_batch = wine_batch_split.wine_batch_split_batches.create!(
          wine_batch: batch,
          name: split_data[:name],
          volume_liters: split_data[:volume_liters].to_d
        )

        # Assign vessels to this split batch
        if split_data[:vessel_ids].present?
          split_data[:vessel_ids].each do |vessel_id|
            vessel = input.team.vessels.find(vessel_id)
            wine_batch_split_batch.wine_batch_split_vessels.create!(vessel: vessel)
            vessel.update!(current_wine_batch: batch)
          end
        end
      end

      # Update source batch: remove assigned vessels and update volume
      assigned_vessel_ids = input.split_batches_data.flat_map { |data| data[:vessel_ids] || [] }.uniq
      remaining_vessels = input.source_wine_batch.current_vessels.where.not(id: assigned_vessel_ids)
      total_output_volume = total_split_volume + (input.volume_loss.to_d || 0)
      
      # Calculate remaining volume in source batch
      remaining_volume = input.source_wine_batch.current_volume_liters - total_output_volume
      
      # Update source batch state if provided
      if input.new_state.present?
        input.source_wine_batch.update!(
          state: new_state,
          current_volume_liters: [remaining_volume, 0].max
        )
      else
        input.source_wine_batch.update!(
          current_volume_liters: [remaining_volume, 0].max
        )
      end
      if input.source_wine_batch.intake_event.present?
        input.source_wine_batch.intake_event.update!(total_juice_quantity: [remaining_volume, 0].max)
      end

      Result.new(
        wine_batch_split: wine_batch_split,
        wine_batches: created_batches
      )
    end
  end

  private

  def create_split_batch(team, source_batch, name, volume_liters, vessel_ids, split_at, new_state, user)
    # Create new wine batch
    new_batch = team.wine_batches.create!(
      name: name,
      state: new_state,
      wine_profile: source_batch.wine_profile,
      source_wine_batch: source_batch,
      current_volume_liters: volume_liters
    )

    create_intake_event_for_split_batch(new_batch, source_batch, user, split_at)
    new_batch
  end
  def create_intake_event_for_split_batch(new_batch, source_batch, user, split_at)
    source_intake = source_batch.intake_event
    return unless source_intake

    IntakeEvent.create!(
      user: user,
      vineyard_block: source_intake.vineyard_block,
      wine_batch: new_batch,
      vintage_year: source_intake.vintage_year,
      intake_at: split_at,
      total_juice_quantity: new_batch.current_volume_liters,
      quantity_kg: 0,
    )
  end

  def validate_user!(user, team)
    unless user.member_of?(team)
      raise ArgumentError, "User does not have permission to perform splits for this team"
    end
  end

  def validate_source_batch!(team, source_batch)
    unless source_batch.team_id == team.id
      raise ArgumentError, "Wine batch #{source_batch.name} belongs to a different team"
    end

    if source_batch.terminal_state?
      raise ArgumentError, "Wine batch #{source_batch.name} is in terminal state (#{source_batch.state})"
    end

    if source_batch.current_vessels.empty?
      raise ArgumentError, "Wine batch #{source_batch.name} has no vessels to split"
    end
  end

  def validate_split_batches_data!(source_batch, split_batches_data)
    raise ArgumentError, "At least one split batch required" if split_batches_data.blank?

    split_batches_data.each do |data|
      if data[:name].blank?
        raise ArgumentError, "Split batch name is required"
      end

      volume = data[:volume_liters].to_d
      vessel_ids = Array(data[:vessel_ids] || [])
      
      # Allow zero volume only if all assigned vessels have zero/empty utilization
      if volume < 0
        raise ArgumentError, "Invalid volume for #{data[:name]}: #{volume}. Cannot be negative"
      elsif volume == 0
        # Check if all vessels have zero or empty utilization
        if vessel_ids.any?
          vessels = source_batch.current_vessels.where(id: vessel_ids)
          all_vessels_empty = vessels.all? do |vessel|
            utilization = vessel.current_utilization_liters || 0
            utilization == 0
          end
          
          unless all_vessels_empty
            raise ArgumentError, "Invalid volume for #{data[:name]}: volume is 0 but vessels have non-zero utilization. Either set volume > 0 or use empty vessels"
          end
        else
          # No vessels assigned, zero volume is allowed
        end
      end
    end

    total_split_volume = split_batches_data.sum { |data| data[:volume_liters].to_d }
    if total_split_volume > source_batch.current_volume_liters
      raise ArgumentError, "Total split volume (#{total_split_volume}) exceeds source batch volume (#{source_batch.current_volume_liters})"
    end
  end

  def validate_vessels!(team, source_batch, split_batches_data)
    all_vessel_ids = split_batches_data.flat_map { |data| data[:vessel_ids] || [] }.uniq

    all_vessel_ids.each do |vessel_id|
      vessel = team.vessels.find_by(id: vessel_id)
      unless vessel
        raise ArgumentError, "Vessel with id #{vessel_id} not found"
      end

      unless vessel.current_wine_batch_id == source_batch.id
        raise ArgumentError, "Vessel #{vessel.name} is not assigned to source batch #{source_batch.name}"
      end
    end
  end
end

