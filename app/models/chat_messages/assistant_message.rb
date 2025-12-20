class ChatMessages::AssistantMessage < ChatMessage
  validates :content,
    presence: true

  def to_llm_format
    [ { role: "assistant", content: content } ]
  end
end
