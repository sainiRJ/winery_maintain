require "test_helper"

class BottlingServiceTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_admin)
    @wine_batch = @team.wine_batches.create!(
      name: "2024 Cab",
      state: "post_fermentation",
      current_volume_liters: 600
    )
    @wine_profile = wine_profiles(:team_one_cab_profile)
    @service = BottlingService.new
    @valid_input = BottlingService::Input.new(
      user: @user,
      wine_batch: @wine_batch,
      bottle_capacity_ml: 750,
      bottle_count: 300,
      wine_profile: @wine_profile
    )
  end

  test "creates bottling lot and event with valid input" do
    assert_difference -> { BottlingLot.count } => 1,
                     -> { BottlingEvent.count } => 1 do
      result = @service.create_bottling(@valid_input)

      # Check bottling lot
      assert_equal @team, result.bottling_lot.team
      assert_equal "2024 Cab Bottling", result.bottling_lot.name
      assert_equal 750, result.bottling_lot.bottle_capacity_ml
      assert_equal 300, result.bottling_lot.bottle_count
      assert_equal @wine_profile, result.bottling_lot.wine_profile

      # Check bottling event
      assert_equal @wine_batch, result.bottling_event.wine_batch
      assert_equal result.bottling_lot, result.bottling_event.bottling_lot
      assert_in_delta Time.current, result.bottling_event.bottled_at, 1.second
    end
  end

  test "uses provided name when given" do
    input = @valid_input.dup
    input.name = "Reserve Bottling"

    result = @service.create_bottling(input)
    assert_equal "Reserve Bottling", result.bottling_lot.name
  end

  test "uses wine batch profile when input profile not provided" do
    @wine_batch.update!(wine_profile: @wine_profile)
    input = @valid_input.dup
    input.wine_profile = nil

    result = @service.create_bottling(input)
    assert_equal @wine_profile, result.bottling_lot.wine_profile
  end

  test "input profile overrides wine batch profile" do
    other_profile = wine_profiles(:team_one_chard_profile)
    @wine_batch.update!(wine_profile: @wine_profile)
    input = @valid_input.dup
    input.wine_profile = other_profile

    result = @service.create_bottling(input)
    assert_equal other_profile, result.bottling_lot.wine_profile
  end

  test "fails when no profile is available" do
    input = @valid_input.dup
    input.wine_profile = nil

    error = assert_raises(ArgumentError) do
      @service.create_bottling(input)
    end
    assert_match(/Wine profile required/, error.message)
  end

  test "fails when profile belongs to different team" do
    input = @valid_input.dup
    input.wine_profile = wine_profiles(:team_two_sauv_blanc_profile)

    error = assert_raises(ArgumentError) do
      @service.create_bottling(input)
    end
    assert_match(/Wine profile belongs to different team/, error.message)
  end

  test "validates positive bottle capacity" do
    input = @valid_input.dup
    input.bottle_capacity_ml = -10

    assert_raises(ActiveRecord::RecordInvalid) do
      @service.create_bottling(input)
    end

    input = @valid_input.dup
    input.bottle_capacity_ml = 0

    assert_raises(ActiveRecord::RecordInvalid) do
      @service.create_bottling(input)
    end
  end

  test "validates positive bottle count" do
    input = @valid_input.dup
    input.bottle_count = -5

    assert_raises(ActiveRecord::RecordInvalid) do
      @service.create_bottling(input)
    end

    input = @valid_input.dup
    input.bottle_count = 0

    assert_raises(ActiveRecord::RecordInvalid) do
      @service.create_bottling(input)
    end
  end

  test "prevents bottling the same wine batch twice" do
    # First bottling succeeds
    @service.create_bottling(@valid_input)
    @wine_batch.update!(state: :post_fermentation)

    # Second bottling should fail
    input = @valid_input.dup
    input.name = "Second Bottling"

    assert_raises(ActiveRecord::RecordNotUnique) do
      @service.create_bottling(input)
    end
  end

  test "maintains transaction integrity on error" do
    input = @valid_input.dup
    input.bottle_count = -1

    assert_no_difference [ "BottlingLot.count", "BottlingEvent.count" ] do
      assert_raises(ActiveRecord::RecordInvalid) do
        @service.create_bottling(input)
      end
    end
  end

  test "completes associated work order" do
    work_order = @team.work_orders.create!(
      type: WorkOrder::TYPES["bottle_wine_batch"],
      title: "Bottle Cabernet",
      description: "Bottle 2024 Cab",
      target_date: 1.day.from_now,
      status: "pending",
      workable: @wine_batch,
      creator: @user
    )

    input = @valid_input.dup
    input.work_order = work_order

    @service.create_bottling(input)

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
      @service.create_bottling(input)
    end
    assert_match(/belongs to a different team/, error.message)
  end
end
