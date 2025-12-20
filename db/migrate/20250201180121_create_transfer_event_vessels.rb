class CreateTransferEventVessels < ActiveRecord::Migration[8.0]
  def change
    create_table :transfer_event_vessels do |t|
      t.belongs_to :transfer_event,
        null: false,
        foreign_key: true
      t.belongs_to :vessel,
        null: false,
        foreign_key: true
      t.string :role,
        null: false # 'source' or 'destination'

      t.timestamps

      t.index [ :transfer_event_id, :vessel_id, :role ],
        unique: true,
        name: 'idx_transfer_event_vessels_unique_vessel_role'
    end
  end
end
