class CreateSensoryEvaluations < ActiveRecord::Migration[8.0]
  def change
    create_table :sensory_evaluations do |t|
      t.references :team, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :work_order, null: true, foreign_key: true
      t.string :evaluable_type, null: false
      t.bigint :evaluable_id, null: false
      t.datetime :evaluated_at, null: false
      t.text :notes
      t.jsonb :evaluations, default: {}, null: false

      t.timestamps
    end

    add_index :sensory_evaluations, [ :evaluable_type, :evaluable_id ]
    add_index :sensory_evaluations, :evaluated_at
  end
end
