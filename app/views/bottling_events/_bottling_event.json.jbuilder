json.extract! bottling_event,
  :id,
  :volume_loss,
  :notes

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :bottled_at, bottling_event.bottled_at, bottling_event.bottling_lot.team
json.time_in_team_timezone :created_at, bottling_event.created_at, bottling_event.bottling_lot.team
json.time_in_team_timezone :updated_at, bottling_event.updated_at, bottling_event.bottling_lot.team

json.name bottling_event.bottling_lot&.name || "Bottling Event #{bottling_event.id}"

# Include wine batch data when requested
if local_assigns.fetch(:include_wine_batch, false)
  json.wine_batches bottling_event.all_wine_batches do |wine_batch|
    json.extract! wine_batch,
      :id,
      :name,
      :state,
      :current_volume_liters
  end
end

json.containers bottling_event.bottling_containers do |container|
  json.container_type container.container_type
  json.size container.size
  json.size_unit container.size_unit
  json.total_volume_liters container.total_volume_liters
  json.volume_unit container.volume_unit
  json.quantity container.quantity
end
