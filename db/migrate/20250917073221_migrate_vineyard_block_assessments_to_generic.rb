class MigrateVineyardBlockAssessmentsToGeneric < ActiveRecord::Migration[8.0]
  def up
    # Migrate vineyard block assessments from JSON column to generic assessments table
    # Only migrate vineyard blocks that have non-empty assessments
    execute <<-SQL
      INSERT INTO assessments (
        assessable_type, assessable_id, content, status,
        assessed_at, created_at, updated_at
      )
      SELECT
        'VineyardBlock' as assessable_type,
        id as assessable_id,
        assessment->>'text' as content,
        (assessment->>'status')::assessment_status as status,
        (assessment->>'assessed_at')::timestamp as assessed_at,
        created_at, updated_at
      FROM vineyard_blocks
      WHERE assessment IS NOT NULL 
        AND assessment != '{}'::jsonb
        AND assessment->>'status' IS NOT NULL
        AND assessment->>'text' IS NOT NULL
    SQL
  end

  def down
    # Remove vineyard block assessments from generic assessments table
    execute <<-SQL
      DELETE FROM assessments 
      WHERE assessable_type = 'VineyardBlock'
    SQL
  end
end
