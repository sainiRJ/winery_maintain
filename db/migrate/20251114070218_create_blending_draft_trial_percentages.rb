class CreateBlendingDraftTrialPercentages < ActiveRecord::Migration[8.0]
  def change
    create_table :blending_draft_trial_percentages do |t|
      t.references :blending_draft_trial_option, null: false, foreign_key: true
      t.references :wine_batch, null: false, foreign_key: true
      t.decimal :percentage, precision: 5, scale: 2, null: false

      t.timestamps
    end

    add_index :blending_draft_trial_percentages, 
      [:blending_draft_trial_option_id, :wine_batch_id], 
      unique: true,
      name: "idx_blending_draft_trial_percentages_unique"
  end
end



