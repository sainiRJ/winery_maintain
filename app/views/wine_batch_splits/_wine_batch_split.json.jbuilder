json.extract! wine_batch_split,
  :id,
  :split_at,
  :new_state,
  :reason,
  :total_volume_liters,
  :volume_loss

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :split_at, wine_batch_split.split_at, wine_batch_split.source_wine_batch.team
json.time_in_team_timezone :created_at, wine_batch_split.created_at, wine_batch_split.source_wine_batch.team
json.time_in_team_timezone :updated_at, wine_batch_split.updated_at, wine_batch_split.source_wine_batch.team

if local_assigns.fetch(:include_source_wine_batch, true)
  json.source_wine_batch do
    json.partial! "wine_batches/wine_batch",
      wine_batch: wine_batch_split.source_wine_batch,
      include_intake: false,
      include_current_vessels: false,
      include_originating_blending_event: false,
      include_resulting_blending_event: false,
      include_bottling_event: false,
      include_wine_profile: false,
      include_wine_batch_splits: false
  end
end

if local_assigns.fetch(:include_user, true)
  json.user do
    json.extract! wine_batch_split.user,
      :id,
      :name,
      :email
  end
end

if local_assigns.fetch(:include_wine_batches, true)
  json.wine_batches wine_batch_split.wine_batch_split_batches do |split_batch|
    # Only include wine_batch if it exists (not null for drafts)
    if split_batch.wine_batch.present?
      json.wine_batch do
        json.partial! "wine_batches/wine_batch",
          wine_batch: split_batch.wine_batch,
          include_intake: false,
          include_current_vessels: true,
          include_originating_blending_event: false,
          include_resulting_blending_event: false,
          include_bottling_event: false,
          include_wine_profile: false,
          include_wine_batch_splits: false
      end
    else
      json.wine_batch nil
    end
    json.name split_batch.name
    json.volume_liters split_batch.volume_liters
    json.vessels split_batch.vessels do |vessel|
      json.partial! "vessels/vessel", vessel: vessel
    end
  end
end

