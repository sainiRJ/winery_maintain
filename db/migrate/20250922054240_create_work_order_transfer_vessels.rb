class CreateWorkOrderTransferVessels < ActiveRecord::Migration[8.0]
  def change
    create_table :work_order_transfer_vessels do |t|
      t.references :work_order, null: false, foreign_key: true
      t.references :vessel, null: false, foreign_key: true
      t.references :wine_batch, null: false, foreign_key: true
      t.string :role, null: false
      t.decimal :volume_liters, precision: 10, scale: 2, null: false
      t.boolean :is_completed, default: false

      t.timestamps
    end
    
    add_index :work_order_transfer_vessels, [:work_order_id, :vessel_id, :role], 
              unique: true, name: 'idx_work_order_transfer_vessels_unique'
    add_index :work_order_transfer_vessels, :role
  end
end
