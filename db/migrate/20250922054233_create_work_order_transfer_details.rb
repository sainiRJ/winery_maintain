class CreateWorkOrderTransferDetails < ActiveRecord::Migration[8.0]
  def change
    create_table :work_order_transfer_details do |t|
      t.references :work_order, null: false, foreign_key: true
      t.string :transfer_type, null: false
      t.string :fill_strategy, null: false
      t.decimal :total_input_volume_liters, precision: 10, scale: 2, null: false
      t.decimal :total_output_volume_liters, precision: 10, scale: 2, null: false
      t.text :notes

      t.timestamps
    end
    
    add_index :work_order_transfer_details, :transfer_type
  end
end
