class AddVolumeLossInWorkOrdersTransferDetails < ActiveRecord::Migration[8.0]
  def change
    add_column :work_order_transfer_details, :volume_loss, :decimal, precision: 10, scale: 2, null: true
  end
end
