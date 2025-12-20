class CreateBottlingLots < ActiveRecord::Migration[8.0]
  def change
    create_table :bottling_lots do |t|
      t.references :team,
        null: false,
        foreign_key: true
      t.string :name,
        null: false
      t.integer :bottle_capacity_ml,
        null: false
      t.integer :bottle_count,
        null: false

      t.timestamps

      t.index [ :team_id, :name ],
        unique: true
    end
  end
end
