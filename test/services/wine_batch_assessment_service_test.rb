require "test_helper"

class WineBatchAssessmentServiceTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @user = users(:team_one_admin)
    @wine_batch = @team.wine_batches.create!(
      name: "Assessment Test Batch",
      state: "aging",
      current_volume_liters: 500
    )

    # Create a mock LLM service
    @mock_llm = MockLlmService.new
    @service = WineBatchAssessmentService.new(@mock_llm)
  end

  test "updates wine batch with assessment" do
    # Configure mock to return a valid assessment
    @mock_llm.configure_response({
      status: "attention",
      text: "pH levels are slightly elevated. Consider acid additions in the next 7 days."
    })

    # Service doesn't return anything
    assert_nil @service.assess(@wine_batch)

    # The mock executes its callbacks synchronously, so the wine batch should be updated
    @wine_batch.reload
    assert_equal "attention", @wine_batch.assessment.status
    assert_equal "pH levels are slightly elevated. Consider acid additions in the next 7 days.", @wine_batch.assessment.content
    assert_not_nil @wine_batch.assessment.assessed_at
  end

  test "handles urgent status" do
    @mock_llm.configure_response({
      status: "urgent",
      text: "Critical: SO2 levels dangerously low. Immediate action required to prevent oxidation."
    })

    @service.assess(@wine_batch)

    @wine_batch.reload
    assert_equal "urgent", @wine_batch.assessment.status
    assert_equal "Critical: SO2 levels dangerously low. Immediate action required to prevent oxidation.", @wine_batch.assessment.content
  end

  test "handles ok status" do
    @mock_llm.configure_response({
      status: "ok",
      text: "All parameters within normal ranges. Aging progressing as expected."
    })

    @service.assess(@wine_batch)

    @wine_batch.reload
    assert_equal "ok", @wine_batch.assessment.status
    assert @wine_batch.assessment.ok?
  end

  test "handles invalid JSON response" do
    @mock_llm.configure_invalid_json

    # Service still returns nil, but wine batch shouldn't be updated
    assert_nil @service.assess(@wine_batch)

    @wine_batch.reload
    assert_nil @wine_batch.assessment
  end

  test "handles missing fields" do
    @mock_llm.configure_response({ status: "ok" }) # missing text field

    assert_nil @service.assess(@wine_batch)

    @wine_batch.reload
    assert_nil @wine_batch.assessment
  end

  test "handles invalid status" do
    @mock_llm.configure_response({
      status: "invalid_status",
      text: "Some assessment text"
    })

    assert_nil @service.assess(@wine_batch)

    @wine_batch.reload
    assert_nil @wine_batch.assessment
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
