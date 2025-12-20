class ChatMessage < ApplicationRecord
  belongs_to :chat

  validates :type,
    presence: true
end
