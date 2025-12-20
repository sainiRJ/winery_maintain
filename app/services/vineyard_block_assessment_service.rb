class VineyardBlockAssessmentService
  # Error raised when assessment generation fails
  class Error < StandardError; end

  def initialize(llm_service = nil)
    @llm_service = llm_service || AnthropicLlmService.new(api_key_type: :assessment)
  end

  # Generate an assessment for a Vineyard block asynchronously
  # Updates the vineyard block's assessment when complete
  # @param vineyard_block [VineyardBlock] The vineyard block to assess
  # @param user [User, nil] The user creating the assessment (optional)
  # @return [void]
  def assess(vineyard_block, user: nil)
    report = VineyardBlockReportService.generate(vineyard_block)
    prompt = build_prompt(vineyard_block, report)

    @llm_service.send_message(
      system: prompt,
      history: [
        ChatMessages::UserMessage.build(content: "Generate a vineyard block assessment.")
      ]
    ) do |text_delta, text_block, tool_call, done|
      if text_block.present?
        begin
          assessment_data = parse_assessment(text_block)

          # Create the assessment record
          assessment = create_assessment(vineyard_block, assessment_data, user)

          # Handle issue management based on LLM classification
          handle_llm_classified_issue_management(vineyard_block, assessment, assessment_data[:new_issues], assessment_data[:existing_issues])

          # Recalculate assessment status based on actual active issues
          recalculate_assessment_status(vineyard_block, assessment)
        rescue => e
          Rails.logger.error("❌ FAILED TO UPDATE ASSESSMENT for vineyard block #{vineyard_block.id}: #{e.message}")
        end
      end
    end

    # Return nil as we don't wait for completion
    nil
  end

  private

  def build_prompt(vineyard_block, report)
    # Get ALL issues (including resolved and superseded) for proper classification
    all_issues = vineyard_block.assessment_issues.order(severity: :desc, created_at: :asc)

    # Build context for all issues so LLM can properly classify them
    all_issues_context = if all_issues.any?
      issues_text = all_issues.map do |issue|
        "Issue ID: #{issue.id}, Status: #{issue.issue_status}, Severity: #{issue.severity}, Description: #{issue.description}, Created: #{issue.created_at.strftime('%Y-%m-%d %H:%M')}"
      end.join("\n")
      "\n\nALL ISSUES (For Classification):\n#{issues_text}"
    else
      "\n\nALL ISSUES (For Classification):\nNo issues found."
    end

    # Add resolved issues context for pattern recognition and knowledge transfer
    resolved_issues_context = build_resolved_issues_context(vineyard_block)

    # Combine system prompt with vineyard block report and team profile context
    team_context = TeamProfileContextService.new(vineyard_block.team).generate_context
    
    <<~PROMPT
      #{vineyard_block.team.ensure_config.vineyard_block_assessment_system_prompt}
      #{team_context}
      #{report}
      #{all_issues_context}
      #{resolved_issues_context}
    PROMPT
  end

  def parse_assessment(json_text)
    begin
      # Extract JSON from markdown code blocks if present
      cleaned_json = json_text.strip
      if cleaned_json.start_with?("```json") && cleaned_json.end_with?("```")
        cleaned_json = cleaned_json[7..-4].strip  # Remove ```json and ```
      elsif cleaned_json.start_with?("```") && cleaned_json.end_with?("```")
        cleaned_json = cleaned_json[3..-4].strip   # Remove ``` and ```
      end

      data = JSON.parse(cleaned_json)

      # Validate required fields for new structured format
      unless data["assessment"].present? && data.key?("new_issues") && data.key?("existing_issues")
        raise Error, "Assessment missing required structured fields"
      end

      assessment = data["assessment"]
      new_issues = data["new_issues"]
      existing_issues = data["existing_issues"]

      # Validate assessment fields
      unless assessment["status"].present? && assessment["text"].present?
        raise Error, "Assessment missing required assessment fields"
      end

      # Validate status is valid
      unless [ "ok", "attention", "urgent" ].include?(assessment["status"])
        raise Error, "Invalid status: #{assessment['status']}"
      end

      # Validate existing issues array
      unless existing_issues.is_a?(Array)
        raise Error, "Existing issues field must be an array"
      end

      # Validate new issues array structure
      unless new_issues.is_a?(Array)
        raise Error, "New issues field must be an array"
      end

      # Validate new issues structure and enum values
      new_issues.each_with_index do |new_issue, index|
        unless new_issue.is_a?(Hash)
          raise Error, "New issue #{index} must be a hash"
        end

        unless new_issue["description"].present?
          raise Error, "New issue #{index} missing description"
        end

        unless new_issue["severity"].present?
          raise Error, "New issue #{index} missing severity"
        end

        unless %w[low attention urgent].include?(new_issue["severity"])
          raise Error, "New issue #{index} invalid severity: #{new_issue['severity']}. Must be one of: low, attention, urgent"
        end

        unless new_issue["evidence"].present?
          raise Error, "New issue #{index} missing evidence"
        end
      end

      # Validate existing issues structure and enum values
      existing_issues.each_with_index do |issue, index|
        unless issue.is_a?(Hash)
          raise Error, "Existing issue #{index} must be a hash"
        end

        unless issue["issue_id"].present?
          raise Error, "Existing issue #{index} missing issue_id"
        end

        unless issue["action"].present?
          raise Error, "Existing issue #{index} missing action"
        end

        unless %w[resolve supersede open].include?(issue["action"])
          raise Error, "Existing issue #{index} invalid action: #{issue['action']}. Must be one of: resolve, supersede, open"
        end

        # Validate action-specific required fields
        case issue["action"]
        when "resolve"
          unless issue["resolution_evidence"].present?
            raise Error, "Existing issue #{index} (resolve action) missing resolution_evidence"
          end
        when "supersede"
          unless issue["resolution_evidence"].present?
            raise Error, "Existing issue #{index} (supersede action) missing resolution_evidence"
          end
        end
      end

      # Return structured data with priority-based issue management
      {
        assessment: {
          status: assessment["status"],
          text: assessment["text"]
        },
        new_issues: new_issues, # Array of new issues to be created
        existing_issues: existing_issues
      }
    rescue JSON::ParserError => e
      raise Error, "Invalid JSON format: #{e.message}"
    end
  end

  def create_assessment(vineyard_block, assessment_data, user)
    # Get the previous assessment for linking
    previous_assessment = vineyard_block.assessments.recent.first
    
    # Get current time in team timezone, then convert to UTC for storage
    team = vineyard_block.team
    team_config = team.ensure_config
    team_timezone = ActiveSupport::TimeZone[team_config.timezone] || ActiveSupport::TimeZone["UTC"]
    current_time_in_team_tz = Time.current.in_time_zone(team_timezone)
    assessed_at_utc = current_time_in_team_tz.utc
    
    vineyard_block.assessments.create!(
      content: assessment_data[:assessment][:text],
      status: assessment_data[:assessment][:status],
      user: user,
      previous_assessment: previous_assessment,
      assessed_at: assessed_at_utc
    )
  end

  def handle_llm_classified_issue_management(vineyard_block, assessment, new_issues, existing_issues)
    # Handle new issues creation (can be multiple)
    if new_issues.present? && new_issues.is_a?(Array)
      new_issues.each do |new_issue|
        create_issue(vineyard_block, assessment, new_issue)
      end
    end

    # Handle existing issue updates (resolve/supersede/open actions)
    existing_issues.each do |existing_issue|
      handle_existing_issue(vineyard_block, assessment, existing_issue)
    end

    # Recalculate assessment status after all issue changes
    recalculate_assessment_status(vineyard_block, assessment)
  end

  def recalculate_assessment_status(vineyard_block, assessment)
    # Get current active issues for this vineyard block
    active_issues = vineyard_block.assessment_issues.open

    # Determine status based on highest severity of active issues
    new_status = if active_issues.any?
      highest_severity = active_issues.maximum(:severity)
      case highest_severity
      when "urgent"
        "urgent"
      when "attention"
        "attention"
      when "low"
        "attention"  # Even low severity issues need attention
      else
        "ok"
      end
    else
      "ok"  # No active issues = healthy vineyard block
    end

    # Update assessment status if it changed
    if assessment.status != new_status
      assessment.update!(status: new_status)
    end

    new_status
  end

  def create_issue(vineyard_block, assessment, new_issue)
    issue = AssessmentIssue.create!(
      assessment: assessment,
      description: new_issue["description"],
      severity: new_issue["severity"],
      created_by_assessment: assessment,
      issue_status: "open"
    )

    # Recalculate assessment status after creating new issue
    recalculate_assessment_status(vineyard_block, assessment)
  end

  def handle_existing_issue(vineyard_block, assessment, existing_issue)
    issue_id = existing_issue["issue_id"]
    action = existing_issue["action"]
    issue = vineyard_block.assessment_issues.find_by(id: issue_id)

    return unless issue

    case action
    when "resolve"
      resolve_issue(vineyard_block, assessment, existing_issue)
    when "supersede"
      supersede_issue(vineyard_block, assessment, existing_issue)
    when "open"
      # Just acknowledge the issue stays open - no DB changes needed
    end
  end

  def resolve_issue(vineyard_block, assessment, resolution)
    issue_id = resolution["issue_id"]
    issue = vineyard_block.assessment_issues.find_by(id: issue_id)

    if issue&.open?
      # Resolve the main issue
      issue.resolve!(
        assessment,
        reason: "Issue resolved based on assessment evidence",
        evidence: resolution["resolution_evidence"]
      )

      # Also resolve any child issues that were created in subsequent assessments
      resolve_child_issues(issue, assessment, resolution)

      # Recalculate assessment status after resolving issue
      recalculate_assessment_status(vineyard_block, assessment)
    end
  end

  def supersede_issue(vineyard_block, assessment, supersede_data)
    issue_id = supersede_data["issue_id"]
    issue = vineyard_block.assessment_issues.find_by(id: issue_id)

    if issue&.open?
      # Supersede the main issue
      issue.supersede!(
        assessment,
        reason: "Issue superseded based on assessment evidence"
      )

      # Also resolve any child issues that were created in subsequent assessments
      resolve_child_issues(issue, assessment, supersede_data)

      # Recalculate assessment status after superseding issue
      recalculate_assessment_status(vineyard_block, assessment)
    end
  end

  def resolve_child_issues(parent_issue, assessment, resolution)
    # Find child issues that were created in assessments that came after the parent issue's creation
    child_issues = find_child_issues(parent_issue)

    if child_issues.any?
      # Use the actual resolution evidence from the parent issue instead of generic message
      parent_evidence = if resolution.is_a?(Hash) && resolution["resolution_evidence"].present?
        resolution["resolution_evidence"]
      else
        # Fallback for superseded issues or other cases
        "Parent issue #{parent_issue.issue_status == 'superseded' ? 'superseded' : 'resolved'} - evidence: #{parent_issue.resolution_evidence || 'Issue addressed through assessment'}"
      end

      child_issues.each do |child_issue|
        if child_issue.open?
          child_issue.resolve!(
            assessment,
            reason: "Parent issue #{parent_issue.issue_status == 'superseded' ? 'superseded' : 'resolved'} based on assessment evidence",
            evidence: parent_evidence
          )
        end
      end

      # Recalculate assessment status after resolving child issues
      recalculate_assessment_status(parent_issue.vineyard_block, assessment)
    end
  end

  def find_child_issues(parent_issue)
    # Get the assessment that created the parent issue
    parent_assessment = parent_issue.created_by_assessment

    # Find all assessments that came after the parent assessment
    subsequent_assessments = find_subsequent_assessments(parent_assessment)

    # Find open issues created in those subsequent assessments
    child_issues = []
    subsequent_assessments.each do |assessment|
      child_issues.concat(assessment.created_issues.open)
    end

    child_issues
  end

  def find_subsequent_assessments(start_assessment)
    subsequent_assessments = []
    current_assessment = start_assessment

    # Follow the assessment chain forward to find all subsequent assessments
    while current_assessment.next_assessments.any?
      current_assessment = current_assessment.next_assessments.first
      subsequent_assessments << current_assessment
    end

    subsequent_assessments
  end

  def build_resolved_issues_context(vineyard_block)
    # Get recently resolved issues for pattern recognition and knowledge transfer
    resolved_issues = vineyard_block.assessment_issues
      .resolved
      .includes(:created_by_assessment, :resolved_by_assessment)
      .where("resolved_at >= ?", 90.days.ago)  # Last 90 days of resolved issues
      .order(resolved_at: :desc)
      .limit(10)

    return "\n\nRESOLVED ISSUES (Last 90 days):\nNo recently resolved issues found." if resolved_issues.empty?

    resolved_issues_text = resolved_issues.map do |issue|
      resolved_issue_context(issue)
    end.join("\n\n")

    "\n\nRESOLVED ISSUES (Last 90 days):\n#{resolved_issues_text}"
  end

  def resolved_issue_context(issue)
    creation_assessment = issue.created_by_assessment
    resolution_assessment = issue.resolved_by_assessment

    # Calculate time the issue was open
    time_open = issue.resolved_at - issue.created_at
    days_open = (time_open / 1.day).round(1)
    hours_open = (time_open / 1.hour).round(1)

    context_parts = []
    context_parts << "Issue ID: #{issue.id}"
    context_parts << "Severity: #{issue.severity}"
    context_parts << "Description: #{issue.description}"
    context_parts << "Created: #{issue.created_at.strftime('%Y-%m-%d %H:%M')}"
    context_parts << "Created by Assessment ID: #{creation_assessment&.id || 'Unknown'}"
    context_parts << "Resolved: #{issue.resolved_at.strftime('%Y-%m-%d %H:%M')}"
    context_parts << "Resolved by Assessment ID: #{resolution_assessment&.id || 'Unknown'}"
    context_parts << "Time Open: #{days_open} days (#{hours_open} hours)"

    if issue.resolution_reason.present?
      context_parts << "Resolution Reason: #{issue.resolution_reason}"
    end

    if issue.resolution_evidence.present?
      context_parts << "Resolution Evidence: #{issue.resolution_evidence}"
    end

    context_parts.join("\n")
  end
end
