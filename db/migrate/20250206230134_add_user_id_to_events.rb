class AddUserIdToEvents < ActiveRecord::Migration[7.1]
  def change
    add_reference :intake_events,
      :user,
      null: false,
      foreign_key: true
    add_reference :transfer_events,
      :user,
      null: false,
      foreign_key: true
    add_reference :blending_events,
      :user,
      null: false,
      foreign_key: true
    add_reference :bottling_events,
      :user,
      null: false,
      foreign_key: true
  end
end
