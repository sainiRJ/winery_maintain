class AddVolumeLossToTransferEvents < ActiveRecord::Migration[8.0]
  def change
    add_column :transfer_events, :volume_loss, :decimal, precision: 10, scale: 2
  end
end
