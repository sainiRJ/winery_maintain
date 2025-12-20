class CreateBlendingDraftTrialOptions < ActiveRecord::Migration[8.0]
  def change
    create_table :blending_draft_trial_options do |t|
      t.references :blending_draft, null: false, foreign_key: true
      t.integer :option_number, null: false
      t.text :notes
      t.boolean :selected_option, default: false, null: false

      t.timestamps
    end

    add_index :blending_draft_trial_options, 
      [:blending_draft_id, :option_number], 
      unique: true,
      name: "idx_blending_draft_trial_options_unique"
  end
end



