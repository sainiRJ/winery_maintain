class CreateSensoryEvaluationAttachments < ActiveRecord::Migration[8.0]
  def change
    create_table :sensory_evaluation_attachments do |t|
      t.references :sensory_evaluation, null: false, foreign_key: true
      t.string :file_type, null: false
      t.string :caption
      t.integer :version, null: false, default: 1

      t.timestamps
    end

    add_index :sensory_evaluation_attachments, [ :sensory_evaluation_id, :file_type ]
  end
end
