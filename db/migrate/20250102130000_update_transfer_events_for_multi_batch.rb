class UpdateTransferEventsForMultiBatch < ActiveRecord::Migration[8.0]
  def change
    change_column_null :transfer_events, :old_wine_batch_state, true
    change_column_null :transfer_events, :new_wine_batch_state, true
    change_column_null :transfer_events, :wine_batch_id, true

    add_column :transfer_events, :transfer_type, :string
    add_column :transfer_events, :fill_strategy, :string, default: 'sequential'
  end
end
