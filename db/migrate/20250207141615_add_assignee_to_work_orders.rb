class AddAssigneeToWorkOrders < ActiveRecord::Migration[8.0]
  def change
    add_reference :work_orders,
      :assignee,
      null: true,
      foreign_key: { to_table: :users }
  end
end
