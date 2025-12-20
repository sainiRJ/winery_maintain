class AddCompletionNotesToWorkOrders < ActiveRecord::Migration[8.0]
  def change
    add_column :work_orders, :completion_notes, :text
    add_column :work_orders, :completion_notes_status, :string
    add_column :work_orders, :completion_notes_expires_at, :datetime

    add_index :work_orders, :completion_notes_status
    add_index :work_orders, :completion_notes_expires_at
  end
end
