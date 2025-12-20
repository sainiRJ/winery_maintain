require "test_helper"

class WineBatchAssessmentParserTest < ActiveSupport::TestCase
  def setup
    @service = WineBatchAssessmentService.new
  end

  test "parses new structured assessment format correctly" do
    # Mock LLM response with new structured format
    mock_response = {
      "assessment" => {
        "status" => "attention",
        "text" => "pH level is 3.8, slightly above target range (3.5-3.7). Consider small acid addition within the next 7 days."
      },
      "new_issues" => [
        {
          "description" => "pH levels elevated above target range (3.8 vs 3.5-3.7)",
          "severity" => "attention",
          "evidence" => "Current pH measurement of 3.8 exceeds target range of 3.5-3.7"
        }
      ],
      "existing_issues" => []
    }.to_json

    result = @service.send(:parse_assessment, mock_response)

    assert_equal "attention", result[:assessment][:status]
    assert_equal "pH level is 3.8, slightly above target range (3.5-3.7). Consider small acid addition within the next 7 days.", result[:assessment][:text]
    assert_equal 1, result[:new_issues].length
    assert_equal "pH levels elevated above target range (3.8 vs 3.5-3.7)", result[:new_issues][0]["description"]
    assert_equal 0, result[:existing_issues].length
  end

  test "validates required fields in structured response" do
    # Missing assessment field
    invalid_response = {
      "new_issues" => [],
      "existing_issues" => []
    }.to_json

    assert_raises(WineBatchAssessmentService::Error) do
      @service.send(:parse_assessment, invalid_response)
    end
  end

  test "validates status values in structured response" do
    invalid_response = {
      "assessment" => {
        "status" => "invalid_status",
        "text" => "Test assessment"
      },
      "new_issues" => [],
      "existing_issues" => []
    }.to_json

    assert_raises(WineBatchAssessmentService::Error) do
      @service.send(:parse_assessment, invalid_response)
    end
  end

  test "handles complex issue management scenarios" do
    mock_response = {
      "assessment" => {
        "status" => "urgent",
        "text" => "SO2 levels critically low at 15mg/L (target: 50mg/L). Add SO2 immediately."
      },
      "new_issues" => [
        {
          "description" => "Critical SO2 deficiency creating oxidation risk",
          "severity" => "urgent",
          "evidence" => "SO2 levels at 15mg/L (target: 50mg/L) with visible oxidation signs"
        }
      ],
      "existing_issues" => [
        {
          "issue_id" => "123",
          "action" => "resolve",
          "resolution_evidence" => "SO2 levels increased from 15mg/L to 45mg/L following recent addition"
        },
        {
          "issue_id" => "456",
          "action" => "monitor",
          "monitoring_notes" => "Continue monitoring temperature stability. Escalate if temperature deviates from target range for more than 2 hours."
        }
      ]
    }.to_json

    result = @service.send(:parse_assessment, mock_response)

    assert_equal "urgent", result[:assessment][:status]
    assert_equal 1, result[:new_issues].length
    assert_equal 2, result[:existing_issues].length

    # Verify new issue data
    new_issue = result[:new_issues][0]
    assert_equal "Critical SO2 deficiency creating oxidation risk", new_issue["description"]
    assert_equal "urgent", new_issue["severity"]

    # Verify issue resolution data
    resolution = result[:existing_issues][0]
    assert_equal "123", resolution["issue_id"]
    assert_equal "resolve", resolution["action"]
    assert_equal "SO2 levels increased from 15mg/L to 45mg/L following recent addition", resolution["resolution_evidence"]

    # Verify monitoring data
    monitoring = result[:existing_issues][1]
    assert_equal "456", monitoring["issue_id"]
    assert_equal "monitor", monitoring["action"]
    assert_equal "Continue monitoring temperature stability. Escalate if temperature deviates from target range for more than 2 hours.", monitoring["monitoring_notes"]
  end

  test "handles normal assessment with no issues" do
    mock_response = {
      "assessment" => {
        "status" => "ok",
        "text" => "Batch is aging normally with stable pH (3.6) and alcohol levels (13.2%). All measurements are within target ranges for the profile. No immediate concerns detected."
      },
      "new_issues" => [],
      "existing_issues" => []
    }.to_json

    result = @service.send(:parse_assessment, mock_response)

    assert_equal "ok", result[:assessment][:status]
    assert_equal 0, result[:new_issues].length
    assert_equal 0, result[:existing_issues].length
  end

  test "validates issue arrays are present" do
    invalid_response = {
      "assessment" => {
        "status" => "ok",
        "text" => "Test assessment"
      }
      # Missing new_issues and existing_issues
    }.to_json

    assert_raises(WineBatchAssessmentService::Error) do
      @service.send(:parse_assessment, invalid_response)
    end
  end

  test "validates issue arrays are arrays" do
    invalid_response = {
      "assessment" => {
        "status" => "ok",
        "text" => "Test assessment"
      },
      "new_issues" => "not an array",
      "existing_issues" => []
    }.to_json

    assert_raises(WineBatchAssessmentService::Error) do
      @service.send(:parse_assessment, invalid_response)
    end
  end
end
