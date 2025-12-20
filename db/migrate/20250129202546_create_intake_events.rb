class CreateIntakeEvents < ActiveRecord::Migration[8.0]
  def change
    create_table :intake_events do |t|
      t.references :vineyard_block,
        null: false,
        foreign_key: true
      t.references :wine_batch,
        null: false,
        foreign_key: true
      t.integer :vintage_year,
        null: false
      t.decimal :quantity_kg,
        null: false
      t.decimal :quantity_liters,
        null: false

      t.timestamps
    end
  end
end
