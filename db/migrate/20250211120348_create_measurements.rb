class CreateMeasurements < ActiveRecord::Migration[8.0]
  def change
    create_table :measurements do |t|
      t.belongs_to :team,
        null: false,
        foreign_key: true
      t.belongs_to :wine_batch,
        null: false,
        foreign_key: true
      t.belongs_to :user,
        null: false,
        foreign_key: true
      t.belongs_to :work_order,
        null: true,
        foreign_key: true

      t.jsonb :measurements,
        null: false,
        default: {}
      t.datetime :measured_at,
        null: false
      t.text :notes

      t.timestamps

      t.index :measured_at
    end
  end
end
