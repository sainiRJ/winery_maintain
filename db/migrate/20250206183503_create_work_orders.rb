class CreateWorkOrders < ActiveRecord::Migration[8.0]
  def change
    create_table :work_orders do |t|
      t.belongs_to :team,
        null: false,
        foreign_key: true

      # STI type
      t.string :type,
        null: false

      # Common fields
      t.string :title,
        null: false
      t.text :description,
        null: false
      t.datetime :target_date,
        null: false
      t.string :status,
        null: false

      # Polymorphic association
      t.references :workable,
        polymorphic: true

      # Type-specific fields
      t.jsonb :details,
        null: false,
        default: {}

      t.timestamps
    end

    # Index for STI queries
    add_index :work_orders, :type

    # Index for status queries
    add_index :work_orders, :status

    # Index for target date queries
    add_index :work_orders, :target_date
  end
end
