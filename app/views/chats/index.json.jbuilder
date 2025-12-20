json.paginated @chats,
  partial: "chats/chat",
  as: :chat,
  locals: { include_wine_batch: false }
