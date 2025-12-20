class AddJuiceQuantitiesToIntakeEvents < ActiveRecord::Migration[7.0]
  def change
    # Add new juice quantity fields
    add_column :intake_events, :total_juice_quantity, :decimal, precision: 10, scale: 2, null: true
    add_column :intake_events, :free_run_juice_quantity, :decimal, precision: 10, scale: 2, null: true

    # Make pressed juice quantity optional
    change_column_null :intake_events, :quantity_liters, true
  end
end
