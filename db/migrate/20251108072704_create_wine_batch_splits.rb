class CreateWineBatchSplits < ActiveRecord::Migration[8.0]
  def change
    create_table :wine_batch_splits do |t|
      t.references :source_wine_batch,
        null: false,
        foreign_key: { to_table: :wine_batches }
      t.references :user,
        null: false,
        foreign_key: true
      t.datetime :split_at,
        null: false
      t.string :new_state
      t.text :reason
      t.decimal :total_volume_liters,
        null: false

      t.timestamps
    end

    # Note: t.references automatically creates indexes, so we don't need to add them manually
  end
end
