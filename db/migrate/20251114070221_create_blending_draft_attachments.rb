class CreateBlendingDraftAttachments < ActiveRecord::Migration[8.0]
  def change
    create_table :blending_draft_attachments do |t|
      t.references :blending_draft, null: false, foreign_key: true
      t.string :file_type, null: false
      t.string :caption
      t.integer :version, default: 1, null: false

      t.timestamps
    end

    add_index :blending_draft_attachments, [:blending_draft_id, :file_type]
  end
end



