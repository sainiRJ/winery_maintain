class AddVolumeLossToWineBatchSplits < ActiveRecord::Migration[8.0]
  def change
    add_column :wine_batch_splits, :volume_loss, :decimal, null: true
  end
end
