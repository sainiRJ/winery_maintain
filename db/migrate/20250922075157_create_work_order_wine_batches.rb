class CreateWorkOrderWineBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :work_order_wine_batches do |t|
      t.references :work_order, null: false, foreign_key: true
      t.references :wine_batch, null: false, foreign_key: true

      t.timestamps
    end
    
    add_index :work_order_wine_batches, [:work_order_id, :wine_batch_id], unique: true, name: 'idx_work_order_wine_batches_unique'
  end
end
