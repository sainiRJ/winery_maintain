class AddUsersToWorkOrders < ActiveRecord::Migration[8.0]
  def change
    add_reference :work_orders,
      :creator,
      null: false,
      foreign_key: { to_table: :users }

    add_reference :work_orders,
      :completer,
      null: true,
      foreign_key: { to_table: :users }
  end
end
