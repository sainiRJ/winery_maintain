class AddTeamIdToChats < ActiveRecord::Migration[8.0]
  def change
    add_reference :chats,
      :team,
      null: false,
      foreign_key: true
  end
end
