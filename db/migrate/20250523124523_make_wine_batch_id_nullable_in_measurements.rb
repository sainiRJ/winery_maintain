class MakeWineBatchIdNullableInMeasurements < ActiveRecord::Migration[8.0]
  def change
    change_column_null :measurements, :wine_batch_id, true
  end
end
