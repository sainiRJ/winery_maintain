json.extract! chat,
  :id,
  :created_at,
  :updated_at,
  :title,
  :wine_batch_id,
  :vineyard_block_id,
  :vessel_id

json.wine_batch_name chat.wine_batch&.name
json.vessel_name chat.vessel&.name
json.vineyard_block_name chat.vineyard_block&.name

# Helper method to get the appropriate human-friendly tool call result
def get_human_friendly_tool_call_result(result)
  case result.tool_call.name
  when *Assistant::ToolsVineyard::WORK_ORDERS.map(&:name)
    Assistant::ToolsVineyard.human_friendly_tool_call_result(result)
  when *Assistant::ToolsVessel::WORK_ORDERS.map(&:name)
    Assistant::ToolsVessel.human_friendly_tool_call_result(result)
  else
    Assistant::Tools.human_friendly_tool_call_result(result)
  end
end

if chat.association(:messages).loaded?
  json.messages chat.messages do |message|
    json.created_at message.created_at
    json.content message.content
    case message.type
    when ChatMessages::UserMessage.name
      json.role "user"
    when ChatMessages::AssistantMessage.name
      json.role "assistant"
    when ChatMessages::ToolUse.name
      json.role "tools"
      json.tools message.tool_call_results do |result|
        hftcr = get_human_friendly_tool_call_result(result)
        json.name hftcr[:name]
        json.description hftcr[:description]
        json.id hftcr[:id] if hftcr[:id]
        json.error hftcr[:error] if hftcr[:error]
        json.data result.data
      end
    end
  end
end

if local_assigns.fetch(:include_wine_batch, true) && chat.wine_batch.present?
  json.wine_batch do
    json.partial! "wine_batches/wine_batch",
      wine_batch: chat.wine_batch,
      include_intake: false,
      include_current_vessels: false,
      include_originating_blending_event: false,
      include_resulting_blending_event: false,
      include_bottling_event: false,
      include_wine_profile: false
  end
end

if local_assigns.fetch(:include_vineyard_block, true) && chat.vineyard_block.present?
  json.vineyard_block do
    json.partial! "vineyard_blocks/vineyard_block",
      vineyard_block: chat.vineyard_block
  end
end

if local_assigns.fetch(:include_vessel, true) && chat.vessel.present?
  json.vessel do
    json.partial! "vessels/vessel",
      vessel: chat.vessel
  end
end
