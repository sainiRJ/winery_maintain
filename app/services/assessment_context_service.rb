# Service for formatting assessment data for chat context.
#
# This service provides a unified interface for extracting and formatting
# assessment data from both wine batches and vineyard blocks for use in
# chat system prompts. It handles the different assessment models and
# formats the data consistently.
class AssessmentContextService
  # Generates formatted assessment context for chat system prompts
  # @param assessable [WineBatch|VineyardBlock] The object to get assessment context for
  # @return [Hash] Formatted assessment context data with current assessment, recent assessments, active issues, and summary
  def self.generate_context(assessable)
    new(assessable).generate_context
  end

  def initialize(assessable)
    @assessable = assessable
  end

  # Generates the complete assessment context for the assessable object
  # @return [Hash] Hash containing current_assessment, recent_assessments, active_issues, and assessment_summary
  def generate_context
    Rails.logger.info("🔍 Generating assessment context for #{@assessable.class.name} ID: #{@assessable.id}")

    context = {
      current_assessment: current_assessment_data,
      recent_assessments: recent_assessments_data,
      active_issues: active_issues_data,
      assessment_summary: assessment_summary
    }

    Rails.logger.info("✅ Generated assessment context with #{context[:recent_assessments]&.length || 0} recent assessments and #{context[:active_issues]&.length || 0} active issues")
    context
  end

  private

  # Extracts current assessment data from the assessable object
  # @return [Hash, nil] Hash with status, content, and assessed_at, or nil if no assessment
  def current_assessment_data
    assessment = case @assessable
    when WineBatch
      @assessable.assessment
    when VineyardBlock
      @assessable.assessment
    end

    return nil if assessment.nil?

    team = @assessable.team
    team_config = team.ensure_config
    team_timezone = ActiveSupport::TimeZone[team_config.timezone] || ActiveSupport::TimeZone["UTC"]
    assessed_at_in_team_tz = assessment.assessed_at.in_time_zone(team_timezone).strftime("%Y-%m-%dT%H:%M:%S")
    
    case @assessable
    when WineBatch
      # Wine batch assessment is now a generic Assessment model
      {
        status: assessment.status,
        content: assessment.content,
        assessed_at: assessed_at_in_team_tz
      }
    when VineyardBlock
      # Vineyard block assessment is now a generic Assessment model
      {
        status: assessment.status,
        content: assessment.content,
        assessed_at: assessed_at_in_team_tz
      }
    end
  end

  # Extracts recent assessment history from the assessable object
  # @return [Array<Hash>] Array of recent assessment data (wine batches only, vineyard blocks return empty array)
  def recent_assessments_data
    case @assessable
    when WineBatch
      # Use includes to avoid N+1 queries, limit to 3 most recent assessments
      assessments = @assessable.assessments
        .includes(:user, :created_issues, :resolved_issues)
        .order(assessed_at: :desc)
        .limit(3)

      assessments.map { |assessment| format_wine_batch_assessment(assessment) }
    when VineyardBlock
      # Vineyard blocks only have current assessment (embedded in model)
      # No historical assessments stored separately
      []
    end
  end

  # Extracts active issues from the assessable object
  # @return [Array<Hash>] Array of active issue data (wine batches only, vineyard blocks return empty array)
  def active_issues_data
    case @assessable
    when WineBatch
      # Use includes to avoid N+1 queries, limit to 5 most recent active issues
      issues = @assessable.assessment_issues.open
        .includes(:created_by_assessment)
        .order(created_at: :desc)
        .limit(5)

      issues.map { |issue| format_wine_batch_issue(issue) }
    when VineyardBlock
      # Use includes to avoid N+1 queries, limit to 5 most recent active issues
      issues = @assessable.assessment_issues.open
        .includes(:created_by_assessment)
        .order(created_at: :desc)
        .limit(5)

      issues.map { |issue| format_vineyard_block_issue(issue) }
    end
  end

  # Generates a human-readable summary of the assessment context
  # @return [String] Summary text describing current assessment status and trends
  def assessment_summary
    current = current_assessment_data
    recent = recent_assessments_data
    issues = active_issues_data

    summary_parts = []

    if current
      status_text = case current[:status]
      when "ok"
        "Current assessment shows no issues"
      when "attention"
        "Current assessment indicates minor issues requiring attention"
      when "urgent"
        "Current assessment shows urgent issues requiring immediate action"
      else
        "Assessment status: #{current[:status]}"
      end
      summary_parts << status_text
    end

    if issues.any?
      urgent_count = issues.count { |issue| issue[:severity] == "urgent" }
      attention_count = issues.count { |issue| issue[:severity] == "attention" }

      if urgent_count > 0
        summary_parts << "#{urgent_count} urgent issue(s) requiring immediate attention"
      end
      if attention_count > 0
        summary_parts << "#{attention_count} issue(s) requiring attention"
      end
    end

    if recent.length > 1
      trend = assess_trend(recent)
      summary_parts << "Assessment trend: #{trend}" if trend
    end

    summary_parts.join(". ")
  end

  # Formats a wine batch assessment for context data
  # @param assessment [Assessment] The assessment to format
  # @return [Hash] Formatted assessment data
  def format_wine_batch_assessment(assessment)
    team = @assessable.team
    team_config = team.ensure_config
    team_timezone = ActiveSupport::TimeZone[team_config.timezone] || ActiveSupport::TimeZone["UTC"]
    assessed_at_in_team_tz = assessment.assessed_at.in_time_zone(team_timezone).strftime("%Y-%m-%dT%H:%M:%S")
    
    {
      id: assessment.id,
      status: assessment.status,
      content: assessment.content,
      assessed_at: assessed_at_in_team_tz,
      assessor: assessment.user&.name || "System",
      issues_created: assessment.created_issues.count,
      issues_resolved: assessment.resolved_issues.count
    }
  end

  # Formats a wine batch issue for context data
  # @param issue [AssessmentIssue] The issue to format
  # @return [Hash] Formatted issue data
  def format_wine_batch_issue(issue)
    {
      id: issue.id,
      description: issue.description,
      severity: issue.severity,
      status: issue.issue_status,
      created_at: issue.created_at,
      age_days: ((Time.current - issue.created_at) / 1.day).round(1)
    }
  end

  # Formats a vineyard block issue for context data
  # @param issue [AssessmentIssue] The issue to format
  # @return [Hash] Formatted issue data
  def format_vineyard_block_issue(issue)
    {
      id: issue.id,
      description: issue.description,
      severity: issue.severity,
      status: issue.issue_status,
      created_at: issue.created_at,
      age_days: ((Time.current - issue.created_at) / 1.day).round(1)
    }
  end

  # Assesses the trend of assessment statuses over time
  # @param assessments [Array<Hash>] Array of assessment data with status field
  # @return [String, nil] Trend description or nil if insufficient data
  def assess_trend(assessments)
    return nil if assessments.length < 2

    statuses = assessments.map { |a| a[:status] }

    if statuses.all? { |s| s == "ok" }
      "improving"
    elsif statuses.first == "urgent" && statuses.last == "ok"
      "significantly improving"
    elsif statuses.first == "attention" && statuses.last == "ok"
      "improving"
    elsif statuses.first == "ok" && statuses.last == "urgent"
      "deteriorating"
    elsif statuses.first == "ok" && statuses.last == "attention"
      "declining"
    else
      "stable"
    end
  end
end
