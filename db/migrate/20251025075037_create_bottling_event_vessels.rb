class CreateBottlingEventVessels < ActiveRecord::Migration[8.0]
  def change
    create_table :bottling_event_vessels do |t|
      t.references :bottling_event, null: false, foreign_key: true
      t.references :vessel, null: false, foreign_key: true
      t.references :wine_batch, null: false, foreign_key: true
      t.decimal :bottling_volume_liters, null: false
      t.timestamps
    end
  end
end