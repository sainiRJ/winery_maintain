class AddAssessmentToWineBatches < ActiveRecord::Migration[8.0]
  def change
    add_column :wine_batches,
      :assessment,
      :jsonb,
      null: true
  end
end
