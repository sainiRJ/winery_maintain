json.extract! intake_event,
  :id,
  :vintage_year,
  :quantity_kg,
  :quantity_liters,
  :wine_batch_id,
  :vineyard_block_id,
  :berry_weight,
  :cluster_weight,
  :fruit_condition,
  :total_juice_quantity,
  :free_run_juice_quantity

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :intake_at, intake_event.intake_at, intake_event.wine_batch.team
json.time_in_team_timezone :created_at, intake_event.created_at, intake_event.wine_batch.team
json.time_in_team_timezone :updated_at, intake_event.updated_at, intake_event.wine_batch.team

if local_assigns.fetch(:include_wine_batch, true)
  json.wine_batch do
    json.partial! "wine_batches/wine_batch",
      wine_batch: intake_event.wine_batch,
      include_intake: false,
      include_current_vessels: false,
      include_originating_blending_event: false,
      include_resulting_blending_event: false,
      include_bottling_event: false,
      include_wine_profile: false,
      include_wine_batch_splits: false
  end
end

if local_assigns.fetch(:include_vineyard_blocks, true)
  vineyard_blocks_data = []  
  if intake_event.intake_event_vineyard_blocks.any?
    intake_event.intake_event_vineyard_blocks.each do |block_association|
      vineyard_blocks_data << {
        vineyard_block: block_association.vineyard_block,
        percentage_quantity: block_association.percentage_quantity,
        berry_weight: block_association.berry_weight,
        cluster_weight: block_association.cluster_weight,
        fruit_condition: block_association.fruit_condition
      }
    end
  elsif intake_event.vineyard_block.present?
    vineyard_blocks_data << {
      vineyard_block: intake_event.vineyard_block,
      percentage_quantity: 100.0,
      berry_weight: intake_event.berry_weight,
      cluster_weight: intake_event.cluster_weight,
      fruit_condition: intake_event.fruit_condition
    }
  end
  
  json.vineyard_blocks vineyard_blocks_data do |block_data|
    json.vineyard_block do
      json.partial! "vineyard_blocks/vineyard_block",
        vineyard_block: block_data[:vineyard_block]
    end
    json.percentage_quantity block_data[:percentage_quantity]
    json.berry_weight block_data[:berry_weight]
    json.cluster_weight block_data[:cluster_weight]
    json.fruit_condition block_data[:fruit_condition]
  end
end
