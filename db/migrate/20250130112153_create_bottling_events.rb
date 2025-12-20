class CreateBottlingEvents < ActiveRecord::Migration[8.0]
  def change
    create_table :bottling_events do |t|
      t.references :wine_batch,
        null: false,
        foreign_key: true,
        index: { unique: true }
      t.references :bottling_lot,
        null: false,
        foreign_key: true
      t.datetime :bottled_at,
        null: false

      t.timestamps
    end
  end
end
