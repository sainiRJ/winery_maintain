class CreateWineBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :wine_batches do |t|
      t.references :team,
        null: false,
        foreign_key: true
      t.string :state,
        null: false
      t.string :name,
        null: false

      t.timestamps
    end

    add_index :wine_batches,
      [ :team_id, :name ],
      unique: true
  end
end
