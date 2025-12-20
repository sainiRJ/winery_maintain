class CreateBlendingDraftSourceBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :blending_draft_source_batches do |t|
      t.references :blending_draft, null: false, foreign_key: true
      t.references :wine_batch, null: false, foreign_key: true

      t.timestamps
    end

    add_index :blending_draft_source_batches, 
      [:blending_draft_id, :wine_batch_id], 
      unique: true,
      name: "idx_blending_draft_source_batches_unique"
  end
end



