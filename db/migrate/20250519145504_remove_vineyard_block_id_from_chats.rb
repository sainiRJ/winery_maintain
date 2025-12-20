class RemoveVineyardBlockIdFromChats < ActiveRecord::Migration[8.0]
  def change
    remove_column :chats, :vineyard_block_id, :bigint
  end
end
