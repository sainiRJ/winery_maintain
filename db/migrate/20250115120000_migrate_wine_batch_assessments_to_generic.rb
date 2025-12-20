class MigrateWineBatchAssessmentsToGeneric < ActiveRecord::Migration[8.0]
  def up
    # Step 1: Migrate wine_batch_assessments to assessments
    execute <<-SQL
      INSERT INTO assessments (
        assessable_type, assessable_id, content, status,#{' '}
        assessed_at, previous_assessment_id, user_id, created_at, updated_at
      )
      SELECT#{' '}
        'WineBatch' as assessable_type,
        wine_batch_id as assessable_id,
        content, status::text::assessment_status, assessed_at, previous_assessment_id, user_id,
        created_at, updated_at
      FROM wine_batch_assessments
    SQL

    # Step 2: Create mapping of old assessment IDs to new assessment IDs
    execute <<-SQL
      CREATE TEMPORARY TABLE assessment_id_mapping AS
      SELECT#{' '}
        wba.id as old_id,
        a.id as new_id
      FROM wine_batch_assessments wba
      JOIN assessments a ON a.assessable_type = 'WineBatch'#{' '}
        AND a.assessable_id = wba.wine_batch_id
        AND a.content = wba.content
        AND a.status = wba.status::text::assessment_status
        AND a.assessed_at = wba.assessed_at
    SQL

    # Step 3: Update previous_assessment_id references
    execute <<-SQL
      UPDATE assessments#{' '}
      SET previous_assessment_id = aim.new_id
      FROM assessment_id_mapping aim
      WHERE assessments.previous_assessment_id = aim.old_id
    SQL

    # Step 4: Migrate wine_batch_issues to assessment_issues
    execute <<-SQL
      INSERT INTO assessment_issues (
        assessment_id, description, issue_status, severity,
        resolved_at, resolution_reason, resolution_evidence,
        created_by_assessment_id, resolved_by_assessment_id,
        created_at, updated_at
      )
      SELECT#{' '}
        aim_created.new_id as assessment_id,
        wbi.description, wbi.issue_status, wbi.severity,
        wbi.resolved_at, wbi.resolution_reason, wbi.resolution_evidence,
        aim_created.new_id as created_by_assessment_id,
        aim_resolved.new_id as resolved_by_assessment_id,
        wbi.created_at, wbi.updated_at
      FROM wine_batch_issues wbi
      LEFT JOIN assessment_id_mapping aim_created ON aim_created.old_id = wbi.created_by_assessment_id
      LEFT JOIN assessment_id_mapping aim_resolved ON aim_resolved.old_id = wbi.resolved_by_assessment_id
    SQL

    # Step 5: Drop old tables
    drop_table :wine_batch_issues
    drop_table :wine_batch_assessments
  end

  def down
    # This migration is irreversible due to data loss
    raise ActiveRecord::IrreversibleMigration, "Cannot rollback this migration - old tables have been dropped"
  end
end
