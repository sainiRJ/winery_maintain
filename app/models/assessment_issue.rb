class AssessmentIssue < ApplicationRecord
  belongs_to :assessment
  belongs_to :created_by_assessment, class_name: "Assessment"
  belongs_to :resolved_by_assessment, class_name: "Assessment", optional: true

  validates :description, presence: true
  validates :issue_status, presence: true, inclusion: { in: %w[open resolved superseded] }
  validates :severity, presence: true, inclusion: { in: %w[low attention urgent] }

  # Callbacks for status recalculation
  after_create :recalculate_assessment_status_after_create
  after_update :recalculate_assessment_status_after_update, if: :should_recalculate_status?

  # Scopes for common queries
  scope :open, -> { where(issue_status: "open") }
  scope :resolved, -> { where(issue_status: "resolved") }
  scope :superseded, -> { where(issue_status: "superseded") }
  scope :urgent, -> { where(severity: "urgent") }
  scope :attention, -> { where(severity: "attention") }
  scope :low, -> { where(severity: "low") }
  scope :by_severity, ->(severity) { where(severity: severity) }
  scope :by_status, ->(status) { where(issue_status: status) }
  scope :recent, -> { order(created_at: :desc) }

  # Status predicate methods
  def open?
    issue_status == "open"
  end

  def resolved?
    issue_status == "resolved"
  end

  def superseded?
    issue_status == "superseded"
  end

  # Severity predicate methods
  def urgent?
    severity == "urgent"
  end

  def attention?
    severity == "attention"
  end

  def low?
    severity == "low"
  end

  # Issue lifecycle methods
  def resolve!(assessment, reason: nil, evidence: nil)
    update!(
      issue_status: "resolved",
      resolved_at: Time.current,
      resolution_reason: reason,
      resolution_evidence: evidence,
      resolved_by_assessment: assessment
    )
  end

  def supersede!(assessment, reason: nil)
    update!(
      issue_status: "superseded",
      resolved_at: Time.current,
      resolution_reason: reason,
      resolved_by_assessment: assessment
    )
  end

  def reopen!
    update!(
      issue_status: "open",
      resolved_at: nil,
      resolution_reason: nil,
      resolution_evidence: nil,
      resolved_by_assessment: nil
    )
  end

  private

  def should_recalculate_status?
    # Recalculate if issue_status OR severity changed
    saved_change_to_issue_status? || saved_change_to_severity?
  end

  def recalculate_assessment_status_after_create
    puts "🔄 CALLBACK TRIGGERED: recalculate_assessment_status_after_create called!"
    recalculate_latest_assessment_status
  end

  def recalculate_assessment_status_after_update
    puts "🔄 CALLBACK TRIGGERED: recalculate_assessment_status_after_update called!"
    recalculate_latest_assessment_status
  end

  def recalculate_latest_assessment_status
    # Get the latest assessment for this assessable
    latest_assessment = assessment.assessable.assessments.last

    # Call the appropriate service method to recalculate status based on assessable type
    case assessment.assessable
    when WineBatch
      WineBatchAssessmentService.new.send(:recalculate_assessment_status, assessment.assessable, latest_assessment)
    when VineyardBlock
      VineyardBlockAssessmentService.new.send(:recalculate_assessment_status, assessment.assessable, latest_assessment)
    else
      Rails.logger.warn("Unknown assessable type: #{assessment.assessable.class.name}")
    end
  end
end
