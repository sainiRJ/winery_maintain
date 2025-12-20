class AddVineyardBlockIdToChats < ActiveRecord::Migration[8.0]
  def change
    add_reference :chats, :vineyard_block, null: false, foreign_key: true
  end
end
