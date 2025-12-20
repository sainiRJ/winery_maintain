class AddWineBatchIdToTransferEventVessels < ActiveRecord::Migration[8.0]
  def change
    add_column :transfer_event_vessels, :wine_batch_id, :bigint, null: true
    add_foreign_key :transfer_event_vessels, :wine_batches
    add_index :transfer_event_vessels, :wine_batch_id
  end
end
