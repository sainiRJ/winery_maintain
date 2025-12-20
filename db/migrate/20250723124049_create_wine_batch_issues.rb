class CreateWineBatchIssues < ActiveRecord::Migration[8.0]
  def up
    # Create the issue_status enum type first
    execute <<-SQL
      CREATE TYPE issue_status AS ENUM ('open', 'resolved', 'superseded');
    SQL

    # Create the severity enum type
    execute <<-SQL
      CREATE TYPE severity AS ENUM ('low', 'attention', 'urgent');
    SQL

    # Create the table
    create_table :wine_batch_issues do |t|
      t.references :wine_batch, null: false, foreign_key: true, index: false
      t.text :description, null: false
      t.enum :issue_status, enum_type: :issue_status, null: false, default: 'open'
      t.enum :severity, enum_type: :severity, null: false
      t.timestamp :resolved_at, null: true
      t.text :resolution_reason, null: true
      t.text :resolution_evidence, null: true
      t.references :created_by_assessment, null: false, foreign_key: { to_table: :wine_batch_assessments }
      t.references :resolved_by_assessment, null: true, foreign_key: { to_table: :wine_batch_assessments }
      t.timestamps
    end

    # Add indexes for performance
    add_index :wine_batch_issues, :issue_status
    add_index :wine_batch_issues, :severity
    add_index :wine_batch_issues, :resolved_at
    add_index :wine_batch_issues, [ :wine_batch_id, :issue_status ]
    add_index :wine_batch_issues, [ :wine_batch_id, :severity ]
    add_index :wine_batch_issues, [ :wine_batch_id, :created_by_assessment_id ]
  end

  def down
    drop_table :wine_batch_issues

    execute <<-SQL
      DROP TYPE issue_status;
      DROP TYPE severity;
    SQL
  end
end
