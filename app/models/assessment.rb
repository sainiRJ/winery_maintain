class Assessment < ApplicationRecord
  belongs_to :assessable, polymorphic: true
  belongs_to :previous_assessment, class_name: "Assessment", optional: true
  belongs_to :user, optional: true

  has_many :next_assessments, class_name: "Assessment", foreign_key: :previous_assessment_id

  has_many :assessment_issues, dependent: :destroy
  has_many :created_issues, class_name: "AssessmentIssue", foreign_key: :created_by_assessment_id
  has_many :resolved_issues, class_name: "AssessmentIssue", foreign_key: :resolved_by_assessment_id

  validates :content, presence: true
  validates :status, presence: true, inclusion: { in: %w[ok attention urgent] }
  validates :assessed_at, presence: true

  scope :urgent, -> { where(status: "urgent") }
  scope :attention, -> { where(status: "attention") }
  scope :ok, -> { where(status: "ok") }
  scope :recent, -> { order(assessed_at: :desc) }

  def urgent?
    status == "urgent"
  end

  def attention?
    status == "attention"
  end

  def ok?
    status == "ok"
  end
end
