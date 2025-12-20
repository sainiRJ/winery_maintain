class CreateWineBatchSplitVessels < ActiveRecord::Migration[8.0]
  def change
    create_table :wine_batch_split_vessels do |t|
      t.references :wine_batch_split_batch,
        null: false,
        foreign_key: true
      t.references :vessel,
        null: false,
        foreign_key: true

      t.timestamps
    end

    add_index :wine_batch_split_vessels, [ :wine_batch_split_batch_id, :vessel_id ],
      unique: true,
      name: "idx_wine_batch_split_vessels_unique"
  end
end
