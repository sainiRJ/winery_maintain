class AddTransferVolumeLitersToTransferEventVessels < ActiveRecord::Migration[8.0]
  def change
    add_column :transfer_event_vessels, :transfer_volume_liters, :decimal, precision: 10, scale: 2, null: true
  end
end
