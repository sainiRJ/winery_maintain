class CreateWineBatchSplitBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :wine_batch_split_batches do |t|
      t.references :wine_batch_split,
        null: false,
        foreign_key: true
      t.references :wine_batch,
        null: false,
        foreign_key: true
      t.string :name,
        null: false
      t.decimal :volume_liters,
        null: false

      t.timestamps
    end

    add_index :wine_batch_split_batches, [ :wine_batch_split_id, :wine_batch_id ],
      unique: true,
      name: "idx_wine_batch_split_batches_unique"
  end
end
