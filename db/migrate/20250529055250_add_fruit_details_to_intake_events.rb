class AddFruitDetailsToIntakeEvents < ActiveRecord::Migration[7.0]
  def change
    add_column :intake_events, :berry_weight, :decimal, precision: 10, scale: 2, null: true
    add_column :intake_events, :cluster_weight, :decimal, precision: 10, scale: 2, null: true
    add_column :intake_events, :fruit_condition, :string, null: true
  end
end
