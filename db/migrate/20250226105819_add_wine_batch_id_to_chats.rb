class AddWineBatchIdToChats < ActiveRecord::Migration[8.0]
  def change
    add_reference :chats,
      :wine_batch,
      foreign_key: true
  end
end
