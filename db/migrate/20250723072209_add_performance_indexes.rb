class AddPerformanceIndexes < ActiveRecord::Migration[7.1]
  def change
    # Index for wine batch alerts query
    add_index :wine_batches, [ :team_id, :assessment ], where: "assessment IS NOT NULL"

    # Index for recent activities queries - work orders and measurements have team_id
    add_index :work_orders, [ :team_id, :updated_at ]
    add_index :measurements, [ :team_id, :updated_at ]

    # Index for wine batches by team and updated_at
    add_index :wine_batches, [ :team_id, :updated_at ]

    # Index for wine batch assessment status filtering
    add_index :wine_batches, [ :team_id, :assessment ],
              where: "assessment->>'status' IN ('urgent', 'attention')",
              name: 'index_wine_batches_on_team_and_urgent_assessments'

    # Index for work orders by workable (polymorphic)
    add_index :work_orders, [ :workable_type, :workable_id, :status ]

    # Index for measurements by measurable (polymorphic)
    add_index :measurements, [ :measurable_type, :measurable_id, :measured_at ]

    # Index for transfer events by wine_batch_id and updated_at (for recent activities)
    add_index :transfer_events, [ :wine_batch_id, :updated_at ]
  end
end
