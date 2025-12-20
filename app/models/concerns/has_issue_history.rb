module HasIssueHistory
  extend ActiveSupport::Concern

  # Returns formatted issue history for the assessable (WineBatch or VineyardBlock)
  # @return [Hash] Formatted issue history data
  def issue_history
    issues = assessment_issues
      .includes(:created_by_assessment, :resolved_by_assessment, :assessment, 
                created_by_assessment: :user, resolved_by_assessment: :user)
      .order(:created_at)

    formatted_issues = issues.map.with_index(1) do |issue, index|
      {
        id: issue.id,  # Actual issue ID for Python/API consumers
        issue_number: index,  # Sequential number for frontend display
        creation_date: issue.created_at.iso8601,
        issue_content: issue.description,
        resolution_status: issue.issue_status,
        resolution_evidence: issue.resolution_evidence,
        resolution_date: issue.resolved_at&.iso8601,
        resolved_by: issue.resolved_by_assessment&.user&.name,
        created_by: issue.created_by_assessment&.user&.name,
        assessment_id: issue.assessment_id,  # Assessment this issue belongs to (foreign key)
        created_by_assessment_id: issue.created_by_assessment_id,  # Assessment ID that created this issue (for Python child issue resolution)
        resolved_by_assessment_id: issue.resolved_by_assessment_id  # Assessment ID that resolved this issue (for intelligent issue tracking)
      }
    end

    {
      issues: formatted_issues,
      total_count: issues.count,
      resolved_count: issues.resolved.count,
      open_count: issues.open.count
    }
  end
end
