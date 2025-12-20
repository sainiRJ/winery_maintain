class AddStateInWorkOrderWineBatches < ActiveRecord::Migration[8.0]
  def change
    add_column :work_order_wine_batches, :old_state, :string
    add_column :work_order_wine_batches, :future_state, :string
  end
end
