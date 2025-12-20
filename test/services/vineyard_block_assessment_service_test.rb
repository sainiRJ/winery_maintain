require "test_helper"

class VineyardBlockAssessmentServiceTest < ActiveSupport::TestCase
  setup do
    # Create test data manually instead of using fixtures
    @team = Team.create!(name: "Test Team for Assessment Service")
    @user = User.create!(
      email: "test@example.com",
      name: "Test User"
    )
    @team_membership = TeamMembership.create!(
      team: @team,
      user: @user,
      role: "admin"
    )

    @vineyard_block = @team.vineyard_blocks.create!(
      name: "Assessment Test Block",
      variety: "Cabernet Sauvignon",
      grower: "Test Grower",
      zipcode: "94558"
    )

    # Create a mock LLM service
    @mock_llm = MockLlmService.new
    @service = VineyardBlockAssessmentService.new(@mock_llm)
  end

  teardown do
    # Clean up test data
    @vineyard_block&.destroy
    @team_membership&.destroy
    @user&.destroy
    @team&.destroy
  end

  test "updates vineyard block with assessment using assessment column" do
    # Configure mock to return a valid assessment
    @mock_llm.configure_response({
      status: "attention",
      text: "Vineyard needs irrigation; soil moisture is low. Consider watering within 3 days."
    })

    # Service doesn't return anything
    assert_nil @service.assess(@vineyard_block)

    # The mock executes its callbacks synchronously, so the vineyard block should be updated
    @vineyard_block.reload

    # Test assessment data
    assert_equal "attention", @vineyard_block.assessment.status
    assert_equal "Vineyard needs irrigation; soil moisture is low. Consider watering within 3 days.", @vineyard_block.assessment.content
    assert_not_nil @vineyard_block.assessment.assessed_at

    # Test that data is stored in assessment column (not assessment string column)
    raw_json_data = @vineyard_block.read_attribute(:assessment)
    assert raw_json_data.is_a?(Hash)
    assert_equal "attention", raw_json_data["status"]
    assert_equal "Vineyard needs irrigation; soil moisture is low. Consider watering within 3 days.", raw_json_data["text"]
  end

  test "handles urgent status" do
    @mock_llm.configure_response({
      status: "urgent",
      text: "Critical: Frost warning detected! Immediate action required to protect vines."
    })

    @service.assess(@vineyard_block)

    @vineyard_block.reload
    assert_equal "urgent", @vineyard_block.assessment.status
    assert_equal "Critical: Frost warning detected! Immediate action required to protect vines.", @vineyard_block.assessment.content
    assert @vineyard_block.assessment.urgent?
  end

  test "handles ok status" do
    @mock_llm.configure_response({
      status: "ok",
      text: "Vineyard is healthy and progressing well. All parameters within normal ranges."
    })

    @service.assess(@vineyard_block)

    @vineyard_block.reload
    assert_equal "ok", @vineyard_block.assessment.status
    assert @vineyard_block.assessment.ok?
  end

  test "handles invalid JSON response" do
    @mock_llm.configure_invalid_json

    # Service still returns nil, but vineyard block shouldn't be updated
    assert_nil @service.assess(@vineyard_block)

    @vineyard_block.reload
    assert_nil @vineyard_block.assessment
    assert_equal({}, @vineyard_block.read_attribute(:assessment))
  end

  test "handles missing fields" do
    @mock_llm.configure_response({ status: "ok" }) # missing text field

    assert_nil @service.assess(@vineyard_block)

    @vineyard_block.reload
    assert_nil @vineyard_block.assessment
    assert_equal({}, @vineyard_block.read_attribute(:assessment))
  end

  test "handles invalid status" do
    @mock_llm.configure_response({
      status: "invalid_status",
      text: "Some assessment text"
    })

    assert_nil @service.assess(@vineyard_block)

    @vineyard_block.reload
    assert_nil @vineyard_block.assessment
    assert_equal({}, @vineyard_block.read_attribute(:assessment))
  end

  test "builds prompt with vineyard block data" do
    # Test that the service can build a prompt (this tests the private method indirectly)
    report = VineyardBlockReportService.generate(@vineyard_block)
    assert report.include?("Vineyard BATCH REPORT: Assessment Test Block")
    assert report.include?("Variety: Cabernet Sauvignon")
  end

  test "assessment data structure matches wine batch format" do
    @mock_llm.configure_response({
      status: "attention",
      text: "Test assessment for vineyard block"
    })

    @service.assess(@vineyard_block)
    @vineyard_block.reload

    # Verify the assessment object has the same structure as wine batch
    assessment = @vineyard_block.assessment
    assert assessment.respond_to?(:status)
    assert assessment.respond_to?(:text)
    assert assessment.respond_to?(:assessed_at)
    assert assessment.respond_to?(:urgent?)
    assert assessment.respond_to?(:attention?)
    assert assessment.respond_to?(:ok?)

    # Verify the data is stored as JSONB (not string)
    raw_data = @vineyard_block.read_attribute(:assessment)
    assert raw_data.is_a?(Hash)
    assert raw_data.key?("status")
    assert raw_data.key?("text")
    assert raw_data.key?("assessed_at")
  end

  # Helper class for testing
  class MockLlmService
    def configure_response(response)
      @response = response.to_json
      @invalid_json = false
    end

    def configure_invalid_json
      @response = "{this is not valid json:"
      @invalid_json = true
    end

    def send_message(system:, history:, &block)
      # For testing, we'll execute the callback synchronously
      if @invalid_json
        # Just yield the invalid JSON as a text block
        yield nil, @response, nil, false
      else
        # Yield the full text block
        yield nil, @response, nil, false
      end

      # Signal completion
      yield nil, nil, nil, true

      # Return nil to match the real service behavior
      nil
    end
  end
end
