class RenameAttachmentsTableToWorkOrderAttachments < ActiveRecord::Migration[8.0]
  def change
    rename_table :attachments, :work_order_attachments
  end
end
