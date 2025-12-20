class AddIntakeAtToIntakeEvents < ActiveRecord::Migration[7.0]
  def change
    add_column :intake_events, :intake_at, :datetime

    # Backfill existing records to use created_at as intake_at
    reversible do |dir|
      dir.up do
        execute <<-SQL
          UPDATE intake_events
          SET intake_at = created_at
          WHERE intake_at IS NULL
        SQL

        # Make the column required for future records
        change_column_null :intake_events, :intake_at, false
      end
    end
  end
end
