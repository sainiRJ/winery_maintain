class AddFileMetadataToBlendingDraftAttachments < ActiveRecord::Migration[8.0]
  def change
    add_column :blending_draft_attachments, :file_url, :text
    add_column :blending_draft_attachments, :original_filename, :string
    add_column :blending_draft_attachments, :file_size, :integer
    add_column :blending_draft_attachments, :content_type, :string
  end
end
