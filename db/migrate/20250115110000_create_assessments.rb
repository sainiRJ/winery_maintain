class CreateAssessments < ActiveRecord::Migration[8.0]
  def up
    # Create enum types if they don't exist
    execute <<-SQL
      DO $$ BEGIN
        CREATE TYPE assessment_status AS ENUM ('ok', 'attention', 'urgent');
      EXCEPTION
        WHEN duplicate_object THEN null;
      END $$;
    SQL

    execute <<-SQL
      DO $$ BEGIN
        CREATE TYPE issue_status AS ENUM ('open', 'resolved', 'superseded');
      EXCEPTION
        WHEN duplicate_object THEN null;
      END $$;
    SQL

    execute <<-SQL
      DO $$ BEGIN
        CREATE TYPE severity AS ENUM ('low', 'attention', 'urgent');
      EXCEPTION
        WHEN duplicate_object THEN null;
      END $$;
    SQL

    # Create assessments table
    create_table :assessments do |t|
      t.references :assessable, polymorphic: true, null: false, index: false
      t.text :content, null: false
      t.enum :status, enum_type: :assessment_status, null: false, default: 'ok'
      t.datetime :assessed_at, null: false
      t.references :previous_assessment, null: true, foreign_key: { to_table: :assessments }
      t.references :user, null: true, foreign_key: true
      t.timestamps
    end

    # Create assessment_issues table
    create_table :assessment_issues do |t|
      t.references :assessment, null: false, foreign_key: true, index: false
      t.text :description, null: false
      t.enum :issue_status, enum_type: :issue_status, null: false, default: 'open'
      t.enum :severity, enum_type: :severity, null: false
      t.datetime :resolved_at, null: true
      t.text :resolution_reason, null: true
      t.text :resolution_evidence, null: true
      t.references :created_by_assessment, null: false, foreign_key: { to_table: :assessments }
      t.references :resolved_by_assessment, null: true, foreign_key: { to_table: :assessments }
      t.timestamps
    end

    # Add indexes for performance
    add_index :assessments, [:assessable_type, :assessable_id], name: 'index_assessments_on_assessable'
    add_index :assessments, :assessed_at
    add_index :assessments, :status
    add_index :assessment_issues, :assessment_id
    add_index :assessment_issues, :issue_status
    add_index :assessment_issues, :severity
    add_index :assessment_issues, :created_at
  end

  def down
    drop_table :assessment_issues
    drop_table :assessments
    
    # Drop enum types
    execute "DROP TYPE IF EXISTS assessment_status CASCADE"
    execute "DROP TYPE IF EXISTS issue_status CASCADE"
    execute "DROP TYPE IF EXISTS severity CASCADE"
  end
end
