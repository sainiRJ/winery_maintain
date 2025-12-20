class Additive < ApplicationRecord
  belongs_to :work_order
  validates :additive_type, :additive_unit, :additive_amount, :status, presence: true

  before_validation :set_default_status, on: :create

  after_save :mark_work_order_complete_if_all_completed

  def mark_work_order_complete_if_all_completed
    work_order.reload
    if work_order.additives.where.not(status: "completed").none? && work_order.status != "completed"
      work_order.update(status: "completed")
    end
  end

  private
  def set_default_status
    self.status ||= "pending"
  end
end
