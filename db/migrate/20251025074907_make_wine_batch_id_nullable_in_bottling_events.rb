class MakeWineBatchIdNullableInBottlingEvents < ActiveRecord::Migration[8.0]
  def change
    # Remove the unique constraint first
    remove_index :bottling_events, :wine_batch_id
    
    # Make wine_batch_id nullable
    change_column_null :bottling_events, :wine_batch_id, true
  end
end