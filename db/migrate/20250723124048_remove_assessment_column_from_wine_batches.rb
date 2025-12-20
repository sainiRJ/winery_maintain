class RemoveAssessmentColumnFromWineBatches < ActiveRecord::Migration[8.0]
  def up
    # Remove the old JSONB assessment column and its related indexes
    remove_index :wine_batches, name: "index_wine_batches_on_team_and_urgent_assessments"
    remove_index :wine_batches, name: "index_wine_batches_on_team_id_and_assessment"
    remove_column :wine_batches, :assessment
  end

  def down
    # Add back the old JSONB assessment column and indexes
    add_column :wine_batches, :assessment, :jsonb

    # Recreate the indexes that were on the assessment column
    add_index :wine_batches, [ :team_id, :assessment ],
      name: "index_wine_batches_on_team_id_and_assessment",
      where: "(assessment IS NOT NULL)"

    add_index :wine_batches, [ :team_id, :assessment ],
      name: "index_wine_batches_on_team_and_urgent_assessments",
      where: "((assessment ->> 'status'::text) = ANY (ARRAY['urgent'::text, 'attention'::text]))"
  end
end
