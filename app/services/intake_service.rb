# Service for creating new wine batches from vineyard block harvests.
#
# This represents the first step in the wine production process, where
# grapes from a vineyard block are processed into must/juice and begin
# their journey as a tracked wine batch.
class IntakeService
  # Input parameters for creating a new intake
  Input = Struct.new(
    :vineyard_blocks_data,  # [Array<Hash>] Array of vineyard block data with metrics
    :user,            # [User] User performing the intake
    :vessels,         # [Array<Hash>] Array of vessel data with quantity_liters
    :wine_profile,    # [WineProfile, nil] Optional wine profile to guide production
    :vintage_year,    # [Integer] Year grapes were harvested
    :quantity_kg,     # [Decimal] Weight of grapes received
    :quantity_liters, # [Decimal] Volume of juice/must after processing
    :name,            # [String, nil] Optional custom name for the wine batch
    :work_order,      # [WorkOrder, nil] Optional work order to complete
    :intake_at,       # [DateTime, nil] When the intake occurred (defaults to current time)
    :total_juice_quantity,    # [Decimal, nil] Total juice quantity in liters
    :free_run_juice_quantity, # [Decimal, nil] Free run juice quantity in liters
    :state,           # [String, nil] Wine batch state (defaults to pre_fermentation)
    keyword_init: true
  )

  # Result of intake creation containing the new records
  Result = Struct.new(
    :wine_batch,    # [WineBatch] The newly created wine batch
    :intake_event,  # [IntakeEvent] The event recording the intake details
    keyword_init: true
  )

  # Creates a new wine batch from vineyard block grapes
  #
  # @param input [Input] Structured input parameters
  # @return [Result] Created wine batch and intake event
  # @raise [ActiveRecord::RecordInvalid] If validation fails
  # @raise [ArgumentError] If validation fails
  def create_intake(input)
    team = input.vineyard_blocks_data.first[:vineyard_block].team
    validate_user!(input.user, team)
    validate_work_order!(input.work_order, team) if input.work_order
    first_block = input.vineyard_blocks_data.first[:vineyard_block]
    name = input.name || "#{first_block.name} #{input.vintage_year}"

    validate_vessels!(team, input.vessels)
    validate_vineyard_blocks_percentage!(input.vineyard_blocks_data)
    validate_wine_profile!(team, input.wine_profile) if input.wine_profile
    validate_wine_batch_state!(input.state) if input.state.present?

    ApplicationRecord.transaction do
      wine_batch = team.wine_batches.create!(
        name:,
        state: input.state || :pre_fermentation,
        wine_profile: input.wine_profile,
        current_volume_liters: input.total_juice_quantity.presence || 0
      )

      # Assign vessels to the wine batch
      input.vessels.each do |vessel_data|
        if vessel_data[:quantity_liters].to_f > 0
          vessel_data[:vessel].update!(current_wine_batch: wine_batch)
        end
      end

      intake_event = IntakeEvent.create!(
        user: input.user,
        vineyard_block: input.vineyard_blocks_data.first[:vineyard_block],
        wine_batch:,
        vintage_year: input.vintage_year,
        quantity_kg: input.quantity_kg,
        quantity_liters: input.quantity_liters,
        intake_at: input.intake_at || Time.current,
        total_juice_quantity: input.total_juice_quantity,
        free_run_juice_quantity: input.free_run_juice_quantity
      )

      input.vineyard_blocks_data.each do |block_data|
        intake_event.intake_event_vineyard_blocks.create!(
          vineyard_block: block_data[:vineyard_block],
          percentage_quantity: block_data[:percentage_quantity],
          berry_weight: block_data[:berry_weight],
          cluster_weight: block_data[:cluster_weight],
          fruit_condition: block_data[:fruit_condition]
        )
      end

      input.vessels.each do |vessel_data|
        intake_event.intake_event_vessels.create!(
          vessel: vessel_data[:vessel],
          utilized_quantity_liters: vessel_data[:quantity_liters]
        )
          vessel_data[:vessel].update!(current_utilization_liters: vessel_data[:quantity_liters])
      end

      # Complete the work order if provided
      if input.work_order.present?
        input.work_order.update!(
          status: "completed",
          completer: input.user
        )
      end

      Result.new(wine_batch:, intake_event:)
    end
  end

  private

  def validate_user!(user, team)
    unless user.member_of?(team)
      raise ArgumentError, "User does not have permission to perform intake for this team"
    end
  end

  def validate_vessels!(team, vessels)
    raise ArgumentError, "No vessels provided" if vessels.blank?

    vessels.each do |vessel_data|
      vessel = vessel_data[:vessel]
      if vessel_data[:quantity_liters] > vessel.capacity_liters
        raise ArgumentError, "Vessel #{vessel.name} has insufficient capacity. It should be less then or equal to #{vessel.capacity_liters}L"
      end
      unless vessel.team_id == team.id
        raise ArgumentError, "Vessel #{vessel.name} belongs to a different team"
      end

      if vessel.current_wine_batch.present?
        raise ArgumentError, "Vessel #{vessel.name} is already in use"
      end
    end
  end

  def validate_wine_profile!(team, wine_profile)
    unless wine_profile.team_id == team.id
      raise ArgumentError, "Wine profile belongs to a different team"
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

  def validate_wine_batch_state!(state)
    unless WineBatch.states.include?(state.to_sym)
      raise ArgumentError, "Invalid wine batch state: #{state}"
    end
  end

  def validate_vineyard_blocks_percentage!(vineyard_blocks_data)
    return if vineyard_blocks_data.blank?

    total_percentage = vineyard_blocks_data.sum { |block_data| block_data[:percentage_quantity] || 0 }
    
    if total_percentage != 100.0
      raise ArgumentError, "Total percentage quantity must equal 100%, but got #{total_percentage}%"
    end
  end
end
