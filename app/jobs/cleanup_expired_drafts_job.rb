class CleanupExpiredDraftsJob < ApplicationJob
  queue_as :default

  def perform
    Rails.logger.info "CleanupExpiredDraftsJob started at #{Time.current.utc}"
    expired_work_orders = WorkOrder.where(
      completion_notes_status: "draft"
    ).where(
      "completion_notes_expires_at <= ?", Time.current.utc
    )

    Rails.logger.info "Current UTC time: #{Time.current.utc}"
    Rails.logger.info "Expired work orders to clean: #{expired_work_orders.pluck(:id).inspect}"

    expired_work_orders.find_each do |work_order|
      Rails.logger.info "Cleaning up expired draft for work order #{work_order.id}"
      Rails.logger.info "Work order expires at: #{work_order.completion_notes_expires_at}"
      attachments_before = work_order.work_order_attachments.pluck(:id, :caption)
      Rails.logger.info "Attachments before: #{attachments_before.inspect}"

      work_order.work_order_attachments
        .where("caption IS NULL OR caption NOT LIKE ?", "Sensory evaluation image%")
        .destroy_all

        attachments_after = work_order.work_order_attachments.pluck(:id, :caption)
      Rails.logger.info "Attachments after: #{attachments_after.inspect}"

      work_order.update!(
        completion_notes: nil,
        completion_notes_status: nil,
        completion_notes_expires_at: nil
      )
    end

    Rails.logger.info "Cleaned up expired drafts. Processed work orders: #{expired_work_orders.pluck(:id).inspect}"
  end
end
