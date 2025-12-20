class ReplaceChatMessageMetadataWithTools < ActiveRecord::Migration[8.0]
  def change
    add_column :chat_messages,
      :tools,
      :jsonb,
      default: [],
      null: false

    remove_column :chat_messages, :metadata
  end
end
