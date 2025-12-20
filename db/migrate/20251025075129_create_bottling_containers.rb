class CreateBottlingContainers < ActiveRecord::Migration[8.0]
  def change
    create_table :bottling_containers do |t|
      t.references :bottling_event, null: false, foreign_key: true
      t.references :wine_batch, null: false, foreign_key: true
      t.string :container_type, null: false # 'bottle', 'can', 'other'
      t.decimal :size, null: false # Size value (750, 1.5, 375, etc.)
      t.string :size_unit, null: false # 'ml', 'l' - unit of the container size
      t.decimal :total_volume_liters, null: false # Total volume to fill
      t.string :volume_unit, null: false, default: 'liters' # 'liters' or 'gallons' for total volume
      t.integer :quantity, null: false
      t.timestamps
    end
  end
end