class CreateBlendingDraftDestinationVessels < ActiveRecord::Migration[8.0]
  def change
    create_table :blending_draft_destination_vessels do |t|
      t.references :blending_draft, null: false, foreign_key: true
      t.references :vessel, null: false, foreign_key: true
      t.decimal :blend_amount_liters, precision: 10, scale: 2

      t.timestamps
    end

    add_index :blending_draft_destination_vessels, 
      [:blending_draft_id, :vessel_id], 
      unique: true,
      name: "idx_blending_draft_destination_vessels_unique"
  end
end



