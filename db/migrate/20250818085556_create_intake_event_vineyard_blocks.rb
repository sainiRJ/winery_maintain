class CreateIntakeEventVineyardBlocks < ActiveRecord::Migration[8.0]
  def change
    create_table :intake_event_vineyard_blocks do |t|
      t.references :intake_event, null: false, foreign_key: true
      t.references :vineyard_block, null: false, foreign_key: true
      t.decimal :percentage_quantity, precision: 10, scale: 2
      t.decimal :berry_weight, precision: 10, scale: 2
      t.decimal :cluster_weight, precision: 10, scale: 2
      t.text :fruit_condition
      t.timestamps
    end

    add_index :intake_event_vineyard_blocks, [:intake_event_id, :vineyard_block_id], 
              unique: true, name: 'index_intake_event_vineyard_blocks_unique'
  end
end
