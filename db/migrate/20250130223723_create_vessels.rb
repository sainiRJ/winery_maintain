class CreateVessels < ActiveRecord::Migration[8.0]
  def change
    create_table :vessels do |t|
      t.references :team,
        null: false,
        foreign_key: true
      # Currently held wine batch, if any.
      t.references :wine_batch,
        null: true,
        foreign_key: true

      # Common properties
      t.string :name,
        null: false
      t.string :vessel_type,
        null: false
      t.decimal :capacity_liters,
        null: false
      t.string :location
      t.text :additional_notes
      t.jsonb :properties,
        null: false,
        default: {}

      # Vessel capabilities
      t.boolean :can_ferment,
        null: false,
        default: false
      t.boolean :can_age,
        null: false,
        default: false
      t.boolean :can_blend,
        null: false,
        default: false
      t.boolean :can_store,
        null: false,
        default: false

      t.timestamps

      t.index [ :team_id, :name ],
        unique: true
    end
  end
end
