require "test_helper"

class WineBatchAssessmentTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @wine_batch = @team.wine_batches.create!(
      name: "Test Wine Batch",
      state: "pre_fermentation",
      current_volume_liters: 100
    )
  end

  test "can create wine batch assessment with valid attributes" do
    assessment = @wine_batch.wine_batch_assessments.build(
      content: "pH levels are within normal range",
      user_status: "ok",
      assessment_type: "initial",
      assessed_at: Time.current
    )

    assert assessment.valid?
    assert assessment.save
  end

  test "requires content" do
    assessment = @wine_batch.wine_batch_assessments.build(
      user_status: "ok",
      assessment_type: "initial",
      assessed_at: Time.current
    )

    assert_not assessment.valid?
    assert_includes assessment.errors[:content], "can't be blank"
  end

  test "requires user_status" do
    assessment = @wine_batch.wine_batch_assessments.build(
      content: "Test content",
      assessment_type: "initial",
      assessed_at: Time.current
    )

    assert_not assessment.valid?
    assert_includes assessment.errors[:user_status], "can't be blank"
  end

  test "requires assessment_type" do
    assessment = @wine_batch.wine_batch_assessments.build(
      content: "Test content",
      user_status: "ok",
      assessed_at: Time.current
    )

    assert_not assessment.valid?
    assert_includes assessment.errors[:assessment_type], "can't be blank"
  end

  test "requires assessed_at" do
    assessment = @wine_batch.wine_batch_assessments.build(
      content: "Test content",
      user_status: "ok",
      assessment_type: "initial"
    )

    assert_not assessment.valid?
    assert_includes assessment.errors[:assessed_at], "can't be blank"
  end

  test "user_status must be valid value" do
    assessment = @wine_batch.wine_batch_assessments.build(
      content: "Test content",
      user_status: "invalid_status",
      assessment_type: "initial",
      assessed_at: Time.current
    )

    assert_not assessment.valid?
    assert_includes assessment.errors[:user_status], "is not included in the list"
  end

  test "accepts valid user_status values" do
    valid_statuses = %w[ok attention urgent]

    valid_statuses.each do |status|
      assessment = @wine_batch.wine_batch_assessments.build(
        content: "Test content for #{status}",
        user_status: status,
        assessment_type: "initial",
        assessed_at: Time.current
      )

      assert assessment.valid?, "Assessment should be valid with status: #{status}"
    end
  end

  test "belongs to wine batch" do
    assessment = @wine_batch.wine_batch_assessments.create!(
      content: "Test content",
      user_status: "ok",
      assessment_type: "initial",
      assessed_at: Time.current
    )

    assert_equal @wine_batch, assessment.wine_batch
  end

  test "status helper methods work correctly" do
    assessment = @wine_batch.wine_batch_assessments.create!(
      content: "Test content",
      user_status: "urgent",
      assessment_type: "initial",
      assessed_at: Time.current
    )

    assert assessment.urgent?
    assert_not assessment.attention?
    assert_not assessment.ok?
  end

  test "scopes work correctly" do
    # Create assessments with different statuses
    @wine_batch.wine_batch_assessments.create!(
      content: "OK assessment",
      user_status: "ok",
      assessment_type: "initial",
      assessed_at: Time.current
    )

    @wine_batch.wine_batch_assessments.create!(
      content: "Attention assessment",
      user_status: "attention",
      assessment_type: "periodic",
      assessed_at: Time.current
    )

    @wine_batch.wine_batch_assessments.create!(
      content: "Urgent assessment",
      user_status: "urgent",
      assessment_type: "manual",
      assessed_at: Time.current
    )

    assert_equal 1, @wine_batch.wine_batch_assessments.urgent.count
    assert_equal 1, @wine_batch.wine_batch_assessments.attention.count
    assert_equal 1, @wine_batch.wine_batch_assessments.ok.count
    assert_equal 3, @wine_batch.wine_batch_assessments.recent.count
  end

  test "recent scope orders by assessed_at descending" do
    old_assessment = @wine_batch.wine_batch_assessments.create!(
      content: "Old assessment",
      user_status: "ok",
      assessment_type: "initial",
      assessed_at: 2.days.ago
    )

    new_assessment = @wine_batch.wine_batch_assessments.create!(
      content: "New assessment",
      user_status: "ok",
      assessment_type: "periodic",
      assessed_at: Time.current
    )

    recent_assessments = @wine_batch.wine_batch_assessments.recent

    assert_equal new_assessment, recent_assessments.first
    assert_equal old_assessment, recent_assessments.last
  end
end
