class CreateVineyardBlocks < ActiveRecord::Migration[8.0]
  def change
    create_table :vineyard_blocks do |t|
      t.references :team,
        null: false,
        foreign_key: true
      t.string :name,
        null: false
      t.string :variety
      t.string :grower
      t.string :vine_spacing
      t.string :trellis_system
      t.string :sub_ava
      t.string :micro_ava
      t.string :soil_type
      t.string :average_vigor
      t.text :additional_notes

      t.timestamps
    end

    add_index :vineyard_blocks, [ :team_id, :name ], unique: true
  end
end
