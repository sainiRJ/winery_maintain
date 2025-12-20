class AddSourceWineBatchIdToWineBatches < ActiveRecord::Migration[8.0]
  def change
    add_reference :wine_batches, :source_wine_batch, foreign_key: { to_table: :wine_batches }
  end
end
