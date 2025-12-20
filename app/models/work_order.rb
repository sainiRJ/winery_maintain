class WorkOrder < ApplicationRecord
  include TriggersWineBatchAssessment
  include TriggersVineyardBlockAssessment

  belongs_to :workable,
    polymorphic: true,
    optional: true
  belongs_to :team
  belongs_to :creator,
    class_name: "User"
  belongs_to :completer,
    class_name: "User",
    optional: true
  belongs_to :assignee,
    class_name: "User",
    optional: true
  has_many :work_order_attachments, dependent: :destroy
  has_many :additives, dependent: :destroy
  has_many :sensory_evaluations, dependent: :destroy
  accepts_nested_attributes_for :additives, allow_destroy: true
  accepts_nested_attributes_for :sensory_evaluations, allow_destroy: true
  enum :status, {
    pending: "pending",
    in_progress: "in_progress",
    completed: "completed",
    cancelled: "cancelled"
  }
  enum :completion_notes_status, {
    draft: "draft",
    submitted: "submitted"
  }

  validates :title,
    presence: true
  validates :description,
    presence: true
  validates :target_date,
    presence: true
  validates :status,
    presence: true,
    inclusion: { in: statuses.keys }
  # validate :target_date_is_future
  validate :completer_presence_for_completed
  validate :assignee_is_team_member
  validate :assignee_has_sufficient_role
  validate :additives_only_for_additive_work_order

  TYPES = {
    "transfer_wine_batch" => WorkOrders::TransferWineBatchWorkOrder.name,
    "bottle_wine_batch" => WorkOrders::BottleWineBatchWorkOrder.name,
    "vineyard_block" => WorkOrders::VineyardBlockWorkOrder.name,
    "vessel_maintenance" => WorkOrders::VesselMaintenanceWorkOrder.name,
    "generic" => WorkOrders::GenericWorkOrder.name,
    "measurement" => WorkOrders::MeasurementWorkOrder.name,
    "additive_order" => WorkOrders::AdditiveWorkOrder.name,
    "sensory_evaluation" => "WorkOrders::SensoryEvaluationWorkOrder"
  }.freeze

  def type_key
    TYPES.invert[type]
  end

  def draft_expired?
    completion_notes_status == "draft" && completion_notes_expires_at.present? && completion_notes_expires_at < Time.current
  end

  def can_edit_completion_notes?
    status == "in_progress" || (status == "completed" && completion_notes_status == "draft" && !draft_expired?)
  end

  def can_submit_completion_notes?
    status == "in_progress" || (status == "completed" && completion_notes_status == "draft" && !draft_expired?)
  end

  def completion_notes_submitted?
    completion_notes_status == "submitted"
  end

  def photos
    work_order_attachments.where(file_type: "photo")
  end

  def documents
    work_order_attachments.where(file_type: "document")
  end

  after_update :mark_all_additives_complete_if_completed

  private

  def wine_batches_to_assess
    if workable_type == "WineBatch" && workable.present?
      [ workable ]
    else
      []
    end
  end

  def vineyard_blocks_to_assess
    if workable_type == "VineyardBlock" && workable.present?
      Rails.logger.info("VineyardBlockAssessment: Triggering assessment for vineyard block #{workable.id}")
      [ workable ]
    else
      Rails.logger.info("VineyardBlockAssessment: No vineyard block to assess (workable_type: #{workable_type}, workable.present?: #{workable.present?})")
      []
    end
  end

  def should_trigger_assessment?
    if workable_type == "WineBatch" && workable.present?
      should_trigger = status.in?(%w[pending completed])
      Rails.logger.info("WineBatchAssessment: should_trigger=#{should_trigger} for wine batch #{workable.id} with status #{status}")
      should_trigger
    elsif workable_type == "VineyardBlock" && workable.present?
      should_trigger = status.in?(%w[pending completed])
      Rails.logger.info("VineyardBlockAssessment: should_trigger=#{should_trigger} for vineyard block #{workable.id} with status #{status}")
      should_trigger
    else
      Rails.logger.info("Assessment: No assessment trigger (workable_type: #{workable_type}, workable.present?: #{workable.present?})")
      false
    end
  end

  def target_date_is_future
    return unless target_date.present?

    if target_date <= Time.current
      errors.add(:target_date, "must be in the future")
    end
  end

  def completer_presence_for_completed
    if status == "completed" && completer.nil?
      errors.add(:completer, "must be present when marking as completed")
    end
  end

  def assignee_is_team_member
    return unless assignee.present?

    unless assignee.member_of?(team)
      errors.add(:assignee, "must be a member of the team")
    end
  end

  def assignee_has_sufficient_role
    return unless assignee.present?

    role = assignee.team_role(team)
    unless role.in?(%w[member admin owner])
      errors.add(:assignee, "must have at least member role")
    end
  end

  def additives_only_for_additive_work_order
    if additives.any? && type != "WorkOrders::AdditiveWorkOrder"
      errors.add(:additives, "can only be associated with AdditiveWorkOrder type")
    end
  end

  def mark_all_additives_complete_if_completed
    if saved_change_to_status? && status == "completed"
      additives.where.not(status: "completed").update_all(status: "completed")
    end
  end
end
