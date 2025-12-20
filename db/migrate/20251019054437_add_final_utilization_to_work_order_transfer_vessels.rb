class AddFinalUtilizationToWorkOrderTransferVessels < ActiveRecord::Migration[8.0]
  def change
    add_column :work_order_transfer_vessels, :final_utilization, :decimal, precision: 10, scale: 2
  end
end
