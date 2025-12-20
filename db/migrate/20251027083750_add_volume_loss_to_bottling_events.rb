class AddVolumeLossToBottlingEvents < ActiveRecord::Migration[8.0]
  def change
    add_column :bottling_events, :volume_loss, :decimal, precision: 10, scale: 2, default: 0
  end
end
