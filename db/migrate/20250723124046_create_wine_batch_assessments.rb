class CreateWineBatchAssessments < ActiveRecord::Migration[8.0]
  def up
    # Create the status enum type first
    execute <<-SQL
      CREATE TYPE status AS ENUM ('ok', 'attention', 'urgent');
    SQL

    # Create the table
    create_table :wine_batch_assessments do |t|
      t.references :wine_batch, null: false, foreign_key: true, index: false
      t.text :content, null: false
      t.enum :status, enum_type: :status, null: false, default: 'ok'
      t.references :previous_assessment, null: true, foreign_key: { to_table: :wine_batch_assessments }
      t.references :user, null: true, foreign_key: true
      t.timestamp :assessed_at, null: false, default: -> { 'CURRENT_TIMESTAMP' }
      t.timestamps
    end

    # Add indexes for performance
    add_index :wine_batch_assessments, :status
    add_index :wine_batch_assessments, :assessed_at
    add_index :wine_batch_assessments, [ :wine_batch_id, :assessed_at ]
    add_index :wine_batch_assessments, [ :wine_batch_id, :status ]
  end

  def down
    drop_table :wine_batch_assessments

    execute <<-SQL
      DROP TYPE status;
    SQL
  end
end
