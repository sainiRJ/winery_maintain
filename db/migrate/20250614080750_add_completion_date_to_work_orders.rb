class AddCompletionDateToWorkOrders < ActiveRecord::Migration[8.0]
  def change
    add_column :work_orders, :completion_date, :datetime
    add_index :work_orders, :completion_date
  end
end
