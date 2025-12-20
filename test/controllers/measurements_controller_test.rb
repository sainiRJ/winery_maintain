require "test_helper"

class MeasurementsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

    # Create a test wine batch
    @wine_batch = @team.wine_batches.create!(
      name: "Test Batch",
      state: "aging",
      current_volume_liters: 600
    )

    # Create a test measurement
    @measurement = @team.measurements.create!(
      wine_batch: @wine_batch,
      user: @admin,
      measured_at: Time.current,
      measurements: {
        "ph" => 3.5,
        "titratable_acidity" => 6.2
      }
    )

    # Create a measurement work order
    @work_order = @team.work_orders.create!(
      type: "WorkOrders::MeasurementWorkOrder",
      title: "Take Measurements",
      description: "Measure pH and acidity",
      status: "pending",
      target_date: 1.day.from_now,
      creator: @admin,
      workable: @wine_batch,
      details: {
        "required_measurements" => [ "ph", "titratable_acidity" ]
      }
    )
  end

  test "index allows team members to list measurements" do
    [ @admin, @member, @owner, @viewer ].each do |user|
      get team_measurements_url(@team), headers: auth_as(user)
      assert_response :success
    end
  end

  test "index denies access to non-members" do
    get team_measurements_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "index filters by wine batch" do
    get team_wine_batch_measurements_url(@team, @wine_batch),
      headers: auth_as(@member)
    assert_response :success

    measurements = response.parsed_body["items"]
    assert_equal 1, measurements.length
    assert_equal @measurement.id, measurements.first["id"]
  end

  test "index filters by user" do
    get team_user_measurements_url(@team, @admin),
      headers: auth_as(@member)
    assert_response :success

    measurements = response.parsed_body["items"]
    assert_equal 1, measurements.length
    assert_equal @measurement.id, measurements.first["id"]
  end

  test "create allows recording measurements" do
    assert_difference("Measurement.count") do
      post team_measurements_url(@team),
        params: {
          measurement: {
            wine_batch_id: @wine_batch.id,
            measured_at: Time.current,
            measurements: {
              "ph" => 3.6,
              "titratable_acidity" => 6.5
            }
          }
        },
        headers: auth_as(@member)
      assert_response :created
    end
  end

  test "create validates measurement types and ranges" do
    post team_measurements_url(@team),
      params: {
        measurement: {
          wine_batch_id: @wine_batch.id,
          measured_at: Time.current,
          measurements: {
            "invalid_type" => 123,
            "ph" => 10.0
          }
        }
      },
      headers: auth_as(@member)
    assert_response :unprocessable_entity

    errors = response.parsed_body["errors"]
    assert_includes errors, "Measurements unknown measurement type: invalid_type"
    assert_includes errors, "Measurements ph value 10.0 outside valid range 2.8..4.5"
  end

  test "create with work order validates required measurements" do
    post team_measurements_url(@team),
      params: {
        measurement: {
          wine_batch_id: @wine_batch.id,
          measured_at: Time.current,
          measurements: {
            "ph" => 3.5
          }
        },
        work_order_id: @work_order.id
      },
      headers: auth_as(@member)
    assert_response :unprocessable_entity
    assert_response_error "Measurement does not satisfy work order requirements"
  end

  test "create with work order and skip_missing flag" do
    assert_difference("Measurement.count") do
      post team_measurements_url(@team),
        params: {
          measurement: {
            wine_batch_id: @wine_batch.id,
            measured_at: Time.current,
            measurements: {
              "ph" => 3.5
            }
          },
          work_order_id: @work_order.id,
          skip_missing: true
        },
        headers: auth_as(@member)
      assert_response :created
    end
  end

  test "create validates measurements are not empty" do
    post team_measurements_url(@team),
      params: {
        measurement: {
          wine_batch_id: @wine_batch.id,
          measured_at: Time.current,
          measurements: {}
        }
      },
      headers: auth_as(@member)
    assert_response :unprocessable_entity
    assert_response_error "Measurements must include at least one measurement"
  end

  test "destroy allows admins to delete measurements" do
    assert_difference("Measurement.count", -1) do
      delete team_measurement_url(@team, @measurement),
        headers: auth_as(@admin)
      assert_response :no_content
    end
  end

  test "destroy denies access to regular members" do
    assert_no_difference("Measurement.count") do
      delete team_measurement_url(@team, @measurement),
        headers: auth_as(@member)
      assert_response :forbidden
    end
  end

  test "supported returns list of supported measurement types" do
    get supported_team_measurements_url(@team), headers: auth_as(@member)
    assert_response :success

    types = response.parsed_body
    assert_includes types.map { |t| t["id"] }, "ph"
    assert_includes types.map { |t| t["id"] }, "titratable_acidity"

    # Verify structure of a measurement type
    ph_type = types.find { |t| t["id"] == "ph" }
    assert_equal "decimal", ph_type["type"]
    assert_equal "pH", ph_type["unit"]
    assert_equal "pH level", ph_type["description"]
    assert_equal 2.8, ph_type["min_value"]
    assert_equal 4.5, ph_type["max_value"]
  end

  test "supported denies access to non-members" do
    get supported_team_measurements_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "completes associated work order" do
    assert_changes -> { @work_order.reload.status },
        from: "pending",
        to: "completed" do
      post team_measurements_url(@team),
        params: {
          measurement: {
            wine_batch_id: @wine_batch.id,
            measured_at: Time.current,
            measurements: {
              "ph" => 3.5,
              "titratable_acidity" => 6.2
            }
          },
          work_order_id: @work_order.id
        },
        headers: auth_as(@member)
      assert_response :created
    end

    assert_equal @member, @work_order.reload.completer
  end
end
