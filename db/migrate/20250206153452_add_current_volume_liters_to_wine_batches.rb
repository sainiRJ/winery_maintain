class AddCurrentVolumeLitersToWineBatches < ActiveRecord::Migration[8.0]
  def change
    add_column :wine_batches,
      :current_volume_liters,
      :decimal,
      null: false,
      default: 0
  end
end
