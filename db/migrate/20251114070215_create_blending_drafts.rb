class CreateBlendingDrafts < ActiveRecord::Migration[8.0]
  def change
    create_table :blending_drafts do |t|
      t.references :team, null: false, foreign_key: true, index: true
      t.references :user, null: false, foreign_key: true, index: true
      t.string :new_blend_name
      t.string :new_blend_vintage
      t.references :wine_profile, null: true, foreign_key: true
      t.datetime :blend_date_time
      t.string :new_state
      t.text :notes
      t.decimal :target_volume_liters, precision: 10, scale: 2
      t.integer :current_step, default: 1, null: false
      t.boolean :is_draft, default: true, null: false

      t.timestamps
    end

    add_index :blending_drafts, :is_draft
  end
end

