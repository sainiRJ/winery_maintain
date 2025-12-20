require "test_helper"

class WorkOrders::MeasurementWorkOrderTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_admin)
    @wine_batch = @team.wine_batches.create!(
      name: "Test Batch",
      state: "aging",
      current_volume_liters: 600
    )
  end

  test "validates required measurements format" do
    # Valid array of measurement types
    order = @team.work_orders.build(
      type: WorkOrders::MeasurementWorkOrder.name,
      title: "Take Measurements",
      description: "Measure pH and acidity",
      status: "pending",
      target_date: 1.day.from_now,
      creator: @user,
      workable: @wine_batch,
      details: {
        "required_measurements" => [ "ph", "titratable_acidity" ]
      }
    )
    assert order.valid?

    # Invalid: not an array
    order.details["required_measurements"] = "ph"
    assert_not order.valid?
    assert_includes order.errors[:details], "required_measurements must be an array"

    # Invalid: contains unknown measurement type
    order.details["required_measurements"] = [ "ph", "invalid_type" ]
    assert_not order.valid?
    assert_includes order.errors[:details], "unknown measurement type: invalid_type"
  end

  test "validates wine batch association" do
    # Valid: associated with wine batch
    order = @team.work_orders.build(
      type: WorkOrders::MeasurementWorkOrder.name,
      title: "Take Measurements",
      description: "Measure pH",
      status: "pending",
      target_date: 1.day.from_now,
      creator: @user,
      workable: @wine_batch,
      details: {
        "required_measurements" => [ "ph" ]
      }
    )
    assert order.valid?

    # Invalid: associated with non-wine batch
    vineyard_block = vineyard_blocks(:team_one_block_a)
    order.workable = vineyard_block
    assert_not order.valid?
    assert_includes order.errors[:workable_type], "must be WineBatch"
  end

  test "validates measurement against requirements" do
    order = @team.work_orders.create!(
      type: WorkOrders::MeasurementWorkOrder.name,
      title: "Take Measurements",
      description: "Measure pH and acidity",
      status: "pending",
      target_date: 1.day.from_now,
      creator: @user,
      workable: @wine_batch,
      details: {
        "required_measurements" => [ "ph", "titratable_acidity" ]
      }
    )

    # Valid measurement with all required values
    measurement = Measurement.new(
      wine_batch: @wine_batch,
      user: @user,
      measured_at: Time.current,
      measurements: {
        "ph" => 3.5,
        "titratable_acidity" => 6.2
      }
    )
    assert order.validate_measurement(measurement)

    # Invalid: missing required measurement
    measurement.measurements = { "ph" => 3.5 }
    assert_not order.validate_measurement(measurement)

    # Invalid: wrong wine batch
    other_batch = @team.wine_batches.create!(
      name: "Other Batch",
      state: "aging",
      current_volume_liters: 500
    )
    measurement.wine_batch = other_batch
    assert_not order.validate_measurement(measurement)
  end

  test "validates required measurements not empty" do
    order = @team.work_orders.build(
      type: WorkOrders::MeasurementWorkOrder.name,
      title: "Take Measurements",
      description: "Empty measurements",
      status: "pending",
      target_date: 1.day.from_now,
      creator: @user,
      workable: @wine_batch,
      details: {
        "required_measurements" => []
      }
    )
    assert_not order.valid?
    assert_includes order.errors[:details], "at least one required measurement must be specified"
  end
end
