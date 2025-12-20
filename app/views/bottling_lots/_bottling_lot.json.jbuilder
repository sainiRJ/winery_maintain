json.extract! bottling_lot,
  :id,
  :name,
  :bottle_capacity_ml,
  :bottle_count

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :created_at, bottling_lot.created_at, bottling_lot.team
json.time_in_team_timezone :updated_at, bottling_lot.updated_at, bottling_lot.team

include_wine_profile = local_assigns.fetch(:include_wine_profile, true)
include_bottling_event = local_assigns.fetch(:include_bottling_event, true)
include_wine_batch = local_assigns.fetch(:include_wine_batch, true)

if include_wine_profile
  json.wine_profile do
    if bottling_lot.wine_profile.present?
      json.partial! "wine_profiles/wine_profile",
        wine_profile: bottling_lot.wine_profile
    else
      json.null!
    end
  end
end

if include_bottling_event
  json.bottling_event do
    json.partial! "bottling_events/bottling_event",
      bottling_event: bottling_lot.bottling_event,
      include_wine_batch:,
      include_bottling_lot: false
  end
end
