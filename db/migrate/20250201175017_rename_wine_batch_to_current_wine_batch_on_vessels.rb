class RenameWineBatchToCurrentWineBatchOnVessels < ActiveRecord::Migration[8.0]
  def change
    rename_column :vessels, :wine_batch_id, :current_wine_batch_id
  end
end
