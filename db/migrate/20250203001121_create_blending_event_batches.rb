class CreateBlendingEventBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :blending_event_batches do |t|
      t.references :blending_event,
        null: false,
        foreign_key: true
      t.references :wine_batch,
        null: false,
        foreign_key: true
      t.decimal :source_volume_liters,
        null: false

      t.timestamps

      t.index [ :blending_event_id, :wine_batch_id ],
        unique: true,
        name: "idx_blending_event_batches_unique_batch"
    end
  end
end
