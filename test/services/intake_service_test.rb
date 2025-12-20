require "test_helper"

class IntakeServiceTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_admin)
    @vineyard_block = vineyard_blocks(:team_one_block_a)

    # Create a wine batch and an occupied vessel
    @wine_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "pre_fermentation",
      current_volume_liters: 600
    )

    @unoccupied_vessel = vessels(:team_one_tank)
    @occupied_vessel = vessels(:team_one_tank).dup
    @occupied_vessel.name = "Tank A-2"
    @occupied_vessel.current_wine_batch = @wine_batch
    @occupied_vessel.save!

    @service = IntakeService.new
    @valid_input = IntakeService::Input.new(
      user: @user,
      vineyard_block: @vineyard_block,
      vintage_year: Time.current.year,
      quantity_kg: 1000.0,
      quantity_liters: 750.0,
      vessels: [ @unoccupied_vessel ]
    )
  end

  test "creates wine batch and assigns vessels" do
    assert_difference [
      "WineBatch.count",
      "IntakeEvent.count",
      "IntakeEventVessel.count"
    ], 1 do
      result = @service.create_intake(@valid_input)

      # Check wine batch
      assert_equal @team, result.wine_batch.team
      assert_equal "pre_fermentation", result.wine_batch.state
      assert_equal "#{@vineyard_block.name} #{Time.current.year}", result.wine_batch.name
      assert_equal @valid_input.quantity_liters, result.wine_batch.current_volume_liters

      # Check intake event
      assert_equal @vineyard_block, result.intake_event.vineyard_block
      assert_equal result.wine_batch, result.intake_event.wine_batch
      assert_equal @valid_input.quantity_kg, result.intake_event.quantity_kg
      assert_equal @valid_input.quantity_liters, result.intake_event.quantity_liters

      # Check vessel assignments
      @unoccupied_vessel.reload
      assert_equal result.wine_batch, @unoccupied_vessel.current_wine_batch
      assert_includes result.intake_event.vessels, @unoccupied_vessel
    end
  end

  test "validates vessels belong to same team" do
    other_team = teams(:team_two)
    other_vessel = vessels(:team_two_tank)
    assert_equal other_team, other_vessel.team

    input = @valid_input.dup
    input.vessels = [ other_vessel ]

    error = assert_raises(ArgumentError) do
      @service.create_intake(input)
    end
    assert_match(/belongs to a different team/, error.message)
  end

  test "validates vessels are not in use" do
    input = @valid_input.dup
    input.vessels = [ @occupied_vessel ]

    error = assert_raises(ArgumentError) do
      @service.create_intake(input)
    end
    assert_match(/already in use/, error.message)
  end

  test "requires at least one vessel" do
    input = @valid_input.dup
    input.vessels = []

    error = assert_raises(ArgumentError) do
      @service.create_intake(input)
    end
    assert_match(/No vessels provided/, error.message)
  end

  test "maintains transaction integrity on error" do
    input = @valid_input.dup
    input.quantity_kg = -1 # This will cause a validation error

    assert_no_difference [
      "WineBatch.count",
      "IntakeEvent.count",
      "IntakeEventVessel.count"
    ] do
      assert_raises(ActiveRecord::RecordInvalid) do
        @service.create_intake(input)
      end
    end

    # Verify vessel wasn't assigned
    @unoccupied_vessel.reload
    assert_nil @unoccupied_vessel.current_wine_batch
  end

  test "creates wine batch with wine profile" do
    profile = wine_profiles(:team_one_cab_profile)
    input = @valid_input.dup
    input.wine_profile = profile

    result = @service.create_intake(input)
    assert_equal profile, result.wine_batch.wine_profile
  end

  test "validates wine profile belongs to same team" do
    other_profile = wine_profiles(:team_two_sauv_blanc_profile)
    input = @valid_input.dup
    input.wine_profile = other_profile

    error = assert_raises(ArgumentError) do
      @service.create_intake(input)
    end
    assert_match(/belongs to a different team/, error.message)
  end

  test "completes associated work order" do
    work_order = @team.work_orders.create!(
      type: WorkOrders::VineyardBlockWorkOrder.name,
      title: "Process harvest",
      description: "Process harvested grapes",
      target_date: 1.day.from_now,
      status: "pending",
      creator: @user,
      workable: @vineyard_block
    )

    input = @valid_input.dup
    input.work_order = work_order

    @service.create_intake(input)

    work_order.reload
    assert_equal "completed", work_order.status
    assert_equal @user, work_order.completer
  end

  test "validates work order team" do
    other_team = teams(:team_two)
    work_order = other_team.work_orders.create!(
      type: WorkOrders::GenericWorkOrder.name,
      title: "Wrong team",
      description: "Should fail",
      target_date: 1.day.from_now,
      status: "pending",
      creator: users(:team_two_owner)
    )

    input = @valid_input.dup
    input.work_order = work_order

    error = assert_raises(ArgumentError) do
      @service.create_intake(input)
    end
    assert_match(/belongs to a different team/, error.message)
  end

  test "creates intake event with custom intake time" do
    custom_time = 2.days.ago
    input = @valid_input.dup
    input.intake_at = custom_time

    result = @service.create_intake(input)

    # Check that the intake_at time was properly set
    assert_equal custom_time.to_i, result.intake_event.intake_at.to_i
  end
end
