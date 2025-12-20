class AddJuiceFieldsToTransferEvents < ActiveRecord::Migration[8.0]
  def change
    add_column :transfer_events, :press_juice, :float
    add_column :transfer_events, :free_run_juice, :float
  end
end
