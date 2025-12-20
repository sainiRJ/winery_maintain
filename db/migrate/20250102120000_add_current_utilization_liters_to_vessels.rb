class AddCurrentUtilizationLitersToVessels < ActiveRecord::Migration[8.0]
  def change
    add_column :vessels, :current_utilization_liters, :decimal, precision: 10, scale: 2, null: true
    add_index :vessels, :current_utilization_liters
  end
end
