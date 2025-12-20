class AddImageFlagToChatMessages < ActiveRecord::Migration[8.0]
  def change
    add_column :chat_messages, :has_image, :boolean, default: false, null: false
    add_index :chat_messages, :has_image
  end
end