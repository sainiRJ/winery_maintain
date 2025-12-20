require "test_helper"

class WorkOrdersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @viewer = users(:team_one_viewer)
    @non_member = users(:team_two_owner)
    @team = teams(:team_one)

    # Create a wine batch for testing
    @wine_batch = @team.wine_batches.create!(
      name: "Test Batch",
      state: "aging",
      current_volume_liters: 600
    )

    # Use fixture for vineyard block
    @vineyard_block = vineyard_blocks(:team_one_block_a)

    # Create test work orders
    @transfer_order = @team.work_orders.create!(
      type: WorkOrder::TYPES["transfer_wine_batch"],
      title: "Transfer Test Batch",
      description: "Moving wine to new vessels for aging",
      target_date: 1.day.from_now,
      status: "pending",
      workable: @wine_batch,
      creator: @admin,
      assignee: @member
    )

    @vineyard_order = @team.work_orders.create!(
      type: WorkOrder::TYPES["vineyard_block"],
      title: "Vineyard Work",
      description: "Routine vineyard maintenance tasks needed",
      target_date: 2.days.from_now,
      status: "pending",
      workable: @vineyard_block,
      creator: @admin,
      assignee: @member
    )

    @generic_order = @team.work_orders.create!(
      type: WorkOrder::TYPES["generic"],
      title: "Generic Work",
      description: "Generic work description",
      status: "completed",
      target_date: 3.days.from_now,
      creator: @admin,
      assignee: @member,
      completer: @member
    )
  end

  test "show generic order" do
    get team_work_order_url(@team, @generic_order),
      headers: auth_as(@member)
    assert_response :success
  end

  test "index lists all team work orders" do
    get team_work_orders_url(@team), headers: auth_as(@member)
    assert_response :success

    orders = response.parsed_body["items"]
    assert_equal 3, orders.length
  end

  test "index filters by wine batch" do
    get team_wine_batch_work_orders_url(@team, @wine_batch),
      headers: auth_as(@member)
    assert_response :success

    orders = response.parsed_body["items"]
    assert_equal 1, orders.length
    assert_equal @transfer_order.id, orders.first["id"]
  end

  test "index filters by vineyard block" do
    get team_vineyard_block_work_orders_url(@team, @vineyard_block),
      headers: auth_as(@member)
    assert_response :success

    orders = response.parsed_body["items"]
    assert_equal 1, orders.length
    assert_equal @vineyard_order.id, orders.first["id"]
  end

  test "show returns work order with workable" do
    get team_work_order_url(@team, @transfer_order),
      headers: auth_as(@member)
    assert_response :success

    order = response.parsed_body
    assert_equal @transfer_order.title, order["title"]
    assert_equal "transfer_wine_batch", order["type"]
    assert_not_nil order["wine_batch"]
    assert_equal @wine_batch.id, order["wine_batch"]["id"]
  end

  test "create transfer work order" do
    assert_difference "WorkOrder.count" do
      post team_work_orders_url(@team),
        params: {
          work_order: {
            type: "transfer_wine_batch",
            title: "New Transfer",
            description: "Moving wine for next phase",
            target_date: 1.day.from_now,
            wine_batch_id: @wine_batch.id
          }
        },
        headers: auth_as(@admin)
      assert_response :created

      order = response.parsed_body
      assert_equal "transfer_wine_batch", order["type"]
      assert_equal @wine_batch.id, order["wine_batch"]["id"]
      assert_equal @admin.id, order["creator"]["id"]
    end
  end

  test "validates target date is in future" do
    post team_work_orders_url(@team),
      params: {
        work_order: {
          type: "generic",
          title: "Past Work",
          description: "Should not be allowed",
          target_date: 1.day.ago
        }
      },
      headers: auth_as(@admin)
    assert_response :unprocessable_entity
    assert_response_error "Target date must be in the future"
  end

  test "update work order" do
    patch team_work_order_url(@team, @transfer_order),
      params: {
        work_order: {
          title: "Updated Title",
          status: "in_progress"
        }
      },
      headers: auth_as(@admin)
    assert_response :success

    @transfer_order.reload
    assert_equal "Updated Title", @transfer_order.title
    assert_equal "in_progress", @transfer_order.status
  end

  test "update sets completer when marking as completed" do
    patch team_work_order_url(@team, @transfer_order),
      params: {
        work_order: {
          status: "completed"
        }
      },
      headers: auth_as(@admin)
    assert_response :success

    @transfer_order.reload
    assert_equal "completed", @transfer_order.status
    assert_equal @admin.id, @transfer_order.completer_id
  end

  test "destroy work order" do
    assert_difference "WorkOrder.count", -1 do
      delete team_work_order_url(@team, @transfer_order),
        headers: auth_as(@admin)
      assert_response :no_content
    end
  end

  test "prevents non-admin from modifying work orders" do
    patch team_work_order_url(@team, @transfer_order),
      params: { work_order: { title: "New Title" } },
      headers: auth_as(@member)
    assert_response :forbidden

    delete team_work_order_url(@team, @transfer_order),
      headers: auth_as(@member)
    assert_response :forbidden
  end

  test "denies access to non-members" do
    get team_work_orders_url(@team), headers: auth_as(@non_member)
    assert_response :forbidden
  end

  test "create with valid assignee" do
    member = users(:team_one_member)

    assert_difference "WorkOrder.count" do
      post team_work_orders_url(@team),
        params: {
          work_order: {
            type: "generic",
            title: "Assigned Task",
            description: "Task for member",
            target_date: 1.day.from_now,
            assignee_id: member.id
          }
        },
        headers: auth_as(@admin)
      assert_response :created

      order = response.parsed_body
      assert_equal member.id, order["assignee"]["id"]
    end
  end

  test "prevents assigning to viewer" do
    viewer = users(:team_one_viewer)

    post team_work_orders_url(@team),
      params: {
        work_order: {
          type: "generic",
          title: "Invalid Assignment",
          description: "Cannot assign to viewer",
          target_date: 1.day.from_now,
          assignee_id: viewer.id
        }
      },
      headers: auth_as(@admin)
    assert_response :unprocessable_entity
    assert_response_error "Assignee must have at least member role"
  end

  test "prevents assigning to non-team-member" do
    non_member = users(:team_two_owner)

    post team_work_orders_url(@team),
      params: {
        work_order: {
          type: "generic",
          title: "Invalid Assignment",
          description: "Cannot assign to non-member",
          target_date: 1.day.from_now,
          assignee_id: non_member.id
        }
      },
      headers: auth_as(@admin)
    assert_response :unprocessable_entity
    assert_response_errors [
      "Assignee must be a member of the team",
      "Assignee must have at least member role"
    ]
  end

  test "index filters by type" do
    # Test filtering transfer work orders
    get team_work_orders_url(@team, type: "transfer_wine_batch"),
      headers: auth_as(@member)
    assert_response :success

    orders = response.parsed_body["items"]
    assert_equal 1, orders.length
    assert_equal @transfer_order.id, orders.first["id"]

    # Test filtering generic work orders
    get team_work_orders_url(@team, type: "generic"),
      headers: auth_as(@member)
    assert_response :success

    orders = response.parsed_body["items"]
    assert_equal 1, orders.length
    assert_equal @generic_order.id, orders.first["id"]
  end

  test "handles invalid type parameter" do
    get team_work_orders_url(@team, type: "invalid_type"),
      headers: auth_as(@member)
    assert_response :success

    # Should return all work orders since type filter was invalid
    orders = response.parsed_body["items"]
    assert_equal 3, orders.length
  end

  test "creates measurement work order with required measurements" do
    assert_difference "WorkOrder.count" do
      post team_work_orders_url(@team),
        params: {
          work_order: {
            type: "measurement",
            title: "Take Measurements",
            description: "Measure pH and acidity",
            target_date: 1.day.from_now,
            wine_batch_id: @wine_batch.id,
            required_measurements: [ "ph", "titratable_acidity" ]
          }
        },
        headers: auth_as(@admin)
      assert_response :created

      order = response.parsed_body
      assert_equal "measurement", order["type"]
      assert_equal [ "ph", "titratable_acidity" ], order["required_measurements"]
      assert_equal @wine_batch.id, order["wine_batch"]["id"]
    end
  end
end
