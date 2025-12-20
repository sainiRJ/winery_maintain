class AddUtilizedQuantityLitersToIntakeEventVessels < ActiveRecord::Migration[8.0]
  def change
    add_column :intake_event_vessels, :utilized_quantity_liters, :decimal, precision: 10, scale: 2
  end
end
