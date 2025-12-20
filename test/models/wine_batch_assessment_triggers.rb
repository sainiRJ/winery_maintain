# test/models/wine_batch_assessment_triggers_test.rb
require "test_helper"

class WineBatchAssessmentTriggersTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_admin)

    # Create a test assessment tracker class
    @assessment_tracker = AssessmentTracker.new

    # Replace the real assessment service with our test version
    @original_assess_method = WineBatchAssessmentService.instance_method(:assess)
    WineBatchAssessmentService.define_method(:assess) do |wine_batch|
      AssessmentTracker.register_assessment(wine_batch.id)
      # Still allow original behavior to happen if wanted
      # @original_assess_method.bind(self).call(wine_batch)
    end

    # Configure jobs to run inline for testing
    ActiveJob::Base.queue_adapter = :inline
  end

  teardown do
    # Restore original method
    WineBatchAssessmentService.define_method(:assess, @original_assess_method)
    # Clear tracked assessments
    AssessmentTracker.clear
  end

  test "wine batch creation triggers assessment" do
    wine_batch = @team.wine_batches.create!(
      name: "New Test Batch",
      state: "pre_fermentation",
      current_volume_liters: 100
    )

    assert_includes AssessmentTracker.assessed_batch_ids, wine_batch.id
  end

  test "wine batch state change triggers assessment" do
    wine_batch = @team.wine_batches.create!(
      name: "State Change Batch",
      state: "pre_fermentation",
      current_volume_liters: 100
    )

    # Clear previous assessments from creation
    AssessmentTracker.clear

    # Change state and ensure it triggers assessment
    wine_batch.update!(state: "fermentation")

    assert_includes AssessmentTracker.assessed_batch_ids, wine_batch.id
  end

  test "wine batch other attribute changes do not trigger assessment" do
    wine_batch = @team.wine_batches.create!(
      name: "No Trigger Batch",
      state: "pre_fermentation",
      current_volume_liters: 100
    )

    # Clear previous assessments from creation
    AssessmentTracker.clear

    # Change name and ensure it doesn't trigger assessment
    wine_batch.update!(name: "Updated Name")

    assert_empty AssessmentTracker.assessed_batch_ids
  end

  test "new measurement triggers assessment" do
    wine_batch = @team.wine_batches.create!(
      name: "Measurement Batch",
      state: "fermentation",
      current_volume_liters: 100
    )

    # Clear previous assessments from creation
    AssessmentTracker.clear

    # Create a measurement and check assessment is triggered
    @team.measurements.create!(
      wine_batch: wine_batch,
      user: @user,
      measured_at: Time.current,
      measurements: { "ph" => 3.5 }
    )

    assert_includes AssessmentTracker.assessed_batch_ids, wine_batch.id
  end

  test "wine batch work order creation triggers assessment" do
    wine_batch = @team.wine_batches.create!(
      name: "Work Order Batch",
      state: "fermentation",
      current_volume_liters: 100
    )

    # Clear previous assessments from creation
    AssessmentTracker.clear

    # Create work order for the wine batch
    @team.work_orders.create!(
      type: WorkOrders::TransferWineBatchWorkOrder.name,
      title: "Test Transfer",
      description: "Test work order",
      target_date: 1.day.from_now,
      creator: @user,
      workable: wine_batch,
      status: "pending"
    )

    assert_includes AssessmentTracker.assessed_batch_ids, wine_batch.id
  end

  test "non-wine batch work orders don't trigger assessment" do
    vineyard_block = vineyard_blocks(:team_one_block_a)
    @team.wine_batches.create!(
      name: "Unrelated Batch",
      state: "fermentation",
      current_volume_liters: 100
    )

    # Clear previous assessments from creation
    AssessmentTracker.clear

    # Create work order for vineyard block
    @team.work_orders.create!(
      type: WorkOrders::VineyardBlockWorkOrder.name,
      title: "Vineyard Work",
      description: "Test vineyard work",
      target_date: 1.day.from_now,
      creator: @user,
      workable: vineyard_block,
      status: "pending"
    )

    assert_empty AssessmentTracker.assessed_batch_ids
  end

  # Helper class to track assessments during tests
  class AssessmentTracker
    class << self
      def register_assessment(wine_batch_id)
        @assessed_batch_ids ||= []
        @assessed_batch_ids << wine_batch_id
      end

      def assessed_batch_ids
        @assessed_batch_ids || []
      end

      def clear
        @assessed_batch_ids = []
      end
    end
  end
end
