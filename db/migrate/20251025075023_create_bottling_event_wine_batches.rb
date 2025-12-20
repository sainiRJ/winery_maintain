class CreateBottlingEventWineBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :bottling_event_wine_batches do |t|
      t.references :bottling_event, null: false, foreign_key: true
      t.references :wine_batch, null: false, foreign_key: true
      t.timestamps
      
      t.index [:bottling_event_id, :wine_batch_id], unique: true
    end
  end
end