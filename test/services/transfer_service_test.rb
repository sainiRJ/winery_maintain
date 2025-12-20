require "test_helper"

class TransferServiceTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_admin)
    @wine_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "post_fermentation",
      current_volume_liters: 1000
    )

    # Source vessel - occupied by wine batch
    @source_vessel = vessels(:team_one_tank)
    @source_vessel.update!(current_wine_batch: @wine_batch)

    # Target vessel - empty and ready
    @destination_vessel = vessels(:team_one_french_barrel)
    @destination_vessel.update!(current_wine_batch: nil)

    @service = TransferService.new
    @valid_input = TransferService::Input.new(
      user: @user,
      wine_batch: @wine_batch,
      destination_vessels: [ @destination_vessel ],
      new_wine_batch_state: "aging",
      input_liters: 1000.0,
      output_liters: 995.0,
      notes: "Routine transfer"
    )
  end

  test "creates transfer event and reassigns vessels" do
    assert_difference -> { TransferEvent.count } => 1,
                     -> { TransferEventVessel.count } => 2 do # 1 src + 1 dest
      result = @service.create_transfer(@valid_input)

      # Check transfer event
      assert_equal @wine_batch, result.transfer_event.wine_batch
      assert_equal "post_fermentation", result.transfer_event.old_wine_batch_state
      assert_equal "aging", result.transfer_event.new_wine_batch_state
      assert_equal 1000.0, result.transfer_event.input_liters
      assert_equal 995.0, result.transfer_event.output_liters
      assert_equal "Routine transfer", result.transfer_event.notes
      assert_in_delta Time.current, result.transfer_event.transferred_at, 1.second

      # Check wine batch state
      assert_equal "aging", @wine_batch.reload.state

      # Check vessel records
      assert_includes result.transfer_event.source_vessels, @source_vessel
      assert_includes result.transfer_event.destination_vessels, @destination_vessel

      # Check vessel assignments
      assert_nil @source_vessel.reload.current_wine_batch
      assert_equal @wine_batch, @destination_vessel.reload.current_wine_batch

      # Check wine batch volume updated
      assert_equal @valid_input.output_liters, @wine_batch.reload.current_volume_liters
    end
  end

  test "accepts custom transfer timestamp" do
    custom_time = 1.hour.ago
    input = @valid_input.dup
    input.transferred_at = custom_time

    result = @service.create_transfer(input)
    assert_in_delta custom_time, result.transfer_event.transferred_at, 1.second
  end

  test "validates destination vessels belong to same team" do
    other_team = teams(:team_two)
    other_vessel = vessels(:team_two_tank)
    assert_equal other_team, other_vessel.team

    input = @valid_input.dup
    input.destination_vessels = [ other_vessel ]

    error = assert_raises(ArgumentError) do
      @service.create_transfer(input)
    end
    assert_match(/belongs to a different team/, error.message)
  end

  test "validates destination vessels are empty" do
    occupied_vessel = vessels(:team_one_tank).dup
    occupied_vessel.name = "Tank A-2"
    occupied_vessel.current_wine_batch = @team.wine_batches.create!(
      name: "Other Batch",
      state: "aging",
      current_volume_liters: 600
    )
    occupied_vessel.save!

    input = @valid_input.dup
    input.destination_vessels = [ occupied_vessel ]

    error = assert_raises(ArgumentError) do
      @service.create_transfer(input)
    end
    assert_match(/already in use/, error.message)
  end

  test "requires at least one destination vessel" do
    input = @valid_input.dup
    input.destination_vessels = []

    error = assert_raises(ArgumentError) do
      @service.create_transfer(input)
    end
    assert_match(/No destination vessels provided/, error.message)
  end

  test "validates wine batch has source vessels" do
    # Create a wine batch without any vessels.
    # NB: Although this shouldn't be possible, we want to ensure the service
    #     handles this gracefully.
    orphaned_batch = @team.wine_batches.create!(
      name: "No Vessels",
      state: "pre_fermentation",
      current_volume_liters: 1000
    )

    input = @valid_input.dup
    input.wine_batch = orphaned_batch

    error = assert_raises(ArgumentError) do
      @service.create_transfer(input)
    end
    assert_match(/has no source vessels/, error.message)
  end

  test "maintains transaction integrity on error" do
    # Set initial volume to test it doesn't change
    @wine_batch.update!(current_volume_liters: 1000.0)

    input = @valid_input.dup
    input.input_liters = -1 # Will fail validation

    assert_no_difference [
      "TransferEvent.count",
      "TransferEventVessel.count"
    ] do
      assert_raises(ActiveRecord::RecordInvalid) do
        @service.create_transfer(input)
      end
    end

    # Verify volume wasn't modified
    assert_equal 1000.0, @wine_batch.reload.current_volume_liters

    # Verify vessels weren't modified
    assert_equal @wine_batch, @source_vessel.reload.current_wine_batch
    assert_nil @destination_vessel.reload.current_wine_batch
  end

  test "validates all destination vessels have required capabilities" do
    # Set up vessels with specific capabilities
    fermenter = @team.vessels.create!(
      name: "Fermenter",
      vessel_type: "fermentation_tank",
      capacity_liters: 1000,
      can_ferment: true,
      can_age: false,
      can_store: false
    )

    aging_barrel = @team.vessels.create!(
      name: "Barrel",
      vessel_type: "oak_barrel",
      capacity_liters: 225,
      can_ferment: false,
      can_age: true,
      can_store: false
    )

    storage_tank = @team.vessels.create!(
      name: "Storage",
      vessel_type: "fermentation_tank",
      capacity_liters: 1000,
      can_ferment: false,
      can_age: false,
      can_store: true
    )

    # Test single incompatible vessel
    input = @valid_input.dup
    input.new_wine_batch_state = "fermentation"
    input.destination_vessels = [ storage_tank ]

    error = assert_raises(ArgumentError) do
      @service.create_transfer(input)
    end
    assert_match(/All target vessels must support fermentation/, error.message)
    assert_match(/Invalid vessels: Storage/, error.message)

    # Test mixed vessel capabilities
    input.destination_vessels = [ fermenter, storage_tank ]

    error = assert_raises(ArgumentError) do
      @service.create_transfer(input)
    end
    assert_match(/All target vessels must support fermentation/, error.message)
    assert_match(/Invalid vessels: Storage/, error.message)

    # Test aging state with non-aging vessels
    input.new_wine_batch_state = "aging"
    input.destination_vessels = [ fermenter, storage_tank ]

    error = assert_raises(ArgumentError) do
      @service.create_transfer(input)
    end
    assert_match(/All target vessels must support aging/, error.message)
    assert_match(/Invalid vessels: Fermenter, Storage/, error.message)

    # Test successful transfer when all vessels are compatible
    input.new_wine_batch_state = "fermentation"
    input.destination_vessels = [ fermenter ]
    assert_nothing_raised do
      @service.create_transfer(input)
    end

    # Re-create wine batch and source vessel for next test
    @wine_batch = @team.wine_batches.create!(
      name: "Another Batch",
      state: "post_fermentation",
      current_volume_liters: 600
    )
    @source_vessel.update!(current_wine_batch: @wine_batch)

    # Test aging with multiple compatible vessels
    input = TransferService::Input.new(
      user: @user,
      wine_batch: @wine_batch,
      destination_vessels: [ aging_barrel, aging_barrel.dup.tap { |v| v.name = "Barrel 2" } ],
      new_wine_batch_state: "aging",
      input_liters: 400,
      output_liters: 395,
      notes: "Moving to barrels"
    )
    assert_nothing_raised do
      @service.create_transfer(input)
    end
  end

  test "completes associated work order" do
    work_order = @team.work_orders.create!(
      type: WorkOrder::TYPES["transfer_wine_batch"],
      title: "Transfer to Barrel",
      description: "Move wine to barrel for aging",
      target_date: 1.day.from_now,
      status: "pending",
      workable: @wine_batch,
      creator: @user
    )

    input = @valid_input.dup
    input.work_order = work_order

    @service.create_transfer(input)
    assert_equal "completed", work_order.reload.status
    assert_equal @user, work_order.completer
  end
end
