class CreateIntakeEventVessels < ActiveRecord::Migration[8.0]
  def change
    create_table :intake_event_vessels do |t|
      t.references :intake_event,
        null: false,
        foreign_key: true
      t.references :vessel,
        null: false,
        foreign_key: true

      t.timestamps

      t.index [ :intake_event_id, :vessel_id ],
        unique: true
    end
  end
end
