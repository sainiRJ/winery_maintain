class CreateBlendingEvents < ActiveRecord::Migration[8.0]
  def change
    create_table :blending_events do |t|
      t.references :wine_batch,
        null: false,
        foreign_key: true
      t.decimal :output_liters,
        null: false
      t.datetime :blended_at,
        null: false
      t.text :notes

      t.timestamps
    end
  end
end
