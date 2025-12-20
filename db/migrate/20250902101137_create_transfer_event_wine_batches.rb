class CreateTransferEventWineBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :transfer_event_wine_batches do |t|
      t.references :transfer_event, null: false, foreign_key: true
      t.references :wine_batch, null: false, foreign_key: true
      t.string :old_state, null: false
      t.string :new_state, null: false
      t.timestamps
    end
    
    add_index :transfer_event_wine_batches, [:transfer_event_id, :wine_batch_id], 
              unique: true, name: 'idx_transfer_event_wine_batches_unique'
  end
end
