class ChangeMeasurementsToPolymorphicAssociation < ActiveRecord::Migration[8.0]
  def up
    # Add new polymorphic columns
    add_column :measurements, :measurable_type, :string
    add_column :measurements, :measurable_id, :bigint

    # Add index for the polymorphic association
    add_index :measurements, [ :measurable_type, :measurable_id ], name: 'index_measurements_on_measurable'

    # Migrate existing data
    execute <<-SQL
      UPDATE measurements#{' '}
      SET measurable_type = 'WineBatch', measurable_id = wine_batch_id#{' '}
      WHERE wine_batch_id IS NOT NULL
    SQL

    execute <<-SQL
      UPDATE measurements#{' '}
      SET measurable_type = 'VineyardBlock', measurable_id = vineyard_block_id#{' '}
      WHERE vineyard_block_id IS NOT NULL
    SQL

    # Remove old columns
    remove_column :measurements, :wine_batch_id
    remove_column :measurements, :vineyard_block_id

    # Remove old indexes
    remove_index :measurements, :wine_batch_id if index_exists?(:measurements, :wine_batch_id)
    remove_index :measurements, :vineyard_block_id if index_exists?(:measurements, :vineyard_block_id)
  end

  def down
    # Add back old columns
    add_column :measurements, :wine_batch_id, :bigint
    add_column :measurements, :vineyard_block_id, :bigint

    # Add back old indexes
    add_index :measurements, :wine_batch_id
    add_index :measurements, :vineyard_block_id

    # Migrate data back
    execute <<-SQL
      UPDATE measurements#{' '}
      SET wine_batch_id = measurable_id#{' '}
      WHERE measurable_type = 'WineBatch'
    SQL

    execute <<-SQL
      UPDATE measurements#{' '}
      SET vineyard_block_id = measurable_id#{' '}
      WHERE measurable_type = 'VineyardBlock'
    SQL

    # Remove new columns
    remove_column :measurements, :measurable_type
    remove_column :measurements, :measurable_id

    # Remove new index
    remove_index :measurements, name: 'index_measurements_on_measurable' if index_exists?(:measurements, [ :measurable_type, :measurable_id ], name: 'index_measurements_on_measurable')
  end
end
