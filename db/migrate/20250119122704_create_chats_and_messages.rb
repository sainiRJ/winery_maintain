class CreateChatsAndMessages < ActiveRecord::Migration[8.0]
  def change
    create_table :chats do |t|
      t.references :user, null: false, foreign_key: true
      t.text :system_prompt,
        null: false
      t.string :title

      t.timestamps
    end

    create_table :chat_messages do |t|
      t.references :chat,
        null: false,
        foreign_key: true
      t.string :type,
        null: false
      t.text :content,
        null: false
      t.jsonb :metadata,
        null: false,
        default: {}

      t.timestamps
    end
    add_index :chat_messages, :type
  end
end
