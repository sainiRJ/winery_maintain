class AddVineyardBlockToMeasurements < ActiveRecord::Migration[8.0]
  def change
    add_reference :measurements, :vineyard_block, foreign_key: true
  end
end
