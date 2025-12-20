json.extract! vessel,
  :id,
  :name,
  :vessel_type,
  :capacity_liters,
  :location,
  :additional_notes,
  :can_ferment,
  :can_age,
  :can_blend,
  :can_store,
  :properties,
  :current_wine_batch_id,
  :current_utilization_liters

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :created_at, vessel.created_at, vessel.team
json.time_in_team_timezone :updated_at, vessel.updated_at, vessel.team

# Add calculated utilization information
json.utilized_quantity_liters vessel.utilized_quantity_liters

include_wine_batch = local_assigns.fetch(:include_wine_batch, true)

if include_wine_batch &&
    vessel.current_wine_batch.present?
  json.current_wine_batch do
    json.partial! "wine_batches/wine_batch",
      wine_batch: vessel.current_wine_batch,
      include_intake: false,
      include_current_vessels: false,
      include_originating_blending_event: false,
      include_resulting_blending_event: false,
      include_bottling_event: false,
      include_wine_profile: false,
      include_wine_batch_splits: false
  end
end
