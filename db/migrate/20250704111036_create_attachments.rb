class CreateAttachments < ActiveRecord::Migration[8.0]
  def change
    create_table :attachments do |t|
      t.references :work_order, null: false, foreign_key: true
      t.string :file_type
      t.string :caption
      t.integer :version

      t.timestamps
    end

    add_index :attachments, :file_type
    add_index :attachments, [ :work_order_id, :file_type ]
  end
end
