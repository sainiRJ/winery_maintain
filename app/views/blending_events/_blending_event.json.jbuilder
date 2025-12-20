json.extract! blending_event,
  :id,
  :output_liters,
  :notes

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :blended_at, blending_event.blended_at, blending_event.wine_batch.team
json.time_in_team_timezone :created_at, blending_event.created_at, blending_event.wine_batch.team
json.time_in_team_timezone :updated_at, blending_event.updated_at, blending_event.wine_batch.team

if local_assigns.fetch(:include_wine_batch, true)
  json.wine_batch do
    json.partial! "wine_batches/wine_batch",
      wine_batch: blending_event.wine_batch,
      include_intake: false,
      include_current_vessels: false,
      include_originating_blending_event: false,
      include_resulting_blending_event: false,
      include_bottling_event: false,
      include_wine_profile: false,
      include_wine_batch_splits: false
  end
end

if local_assigns.fetch(:include_source_batches, true)
  json.source_batches blending_event.blending_event_batches do |contribution|
    json.wine_batch do
      json.partial! "wine_batches/wine_batch",
        wine_batch: contribution.wine_batch,
        include_intake: false,
        include_current_vessels: false,
        include_originating_blending_event: false,
        include_resulting_blending_event: false,
        include_bottling_event: false,
        include_wine_profile: false,
        include_wine_batch_splits: false
    end
    json.source_volume_liters contribution.source_volume_liters
  end
end
