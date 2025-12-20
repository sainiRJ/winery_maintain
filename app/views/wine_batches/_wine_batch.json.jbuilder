json.extract! wine_batch,
  :id,
  :name,
  :state,
  :current_volume_liters

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :created_at, wine_batch.created_at, wine_batch.team
json.time_in_team_timezone :updated_at, wine_batch.updated_at, wine_batch.team

# Cache assessment to avoid multiple method calls
assessment = wine_batch.assessment
if assessment.present?
  json.assessment do
    json.status assessment.status
    json.content assessment.content
    json.time_in_team_timezone :assessed_at, assessment.assessed_at, wine_batch.team
    json.user_id assessment.user_id
    json.previous_assessment_id assessment.previous_assessment_id
  end
end

include_intake = local_assigns.fetch(:include_intake, true)
include_current_vessels = local_assigns.fetch(:include_current_vessels, true)
include_originating_blending_event = local_assigns.fetch(:include_originating_blending_event, true)
include_resulting_blending_event = local_assigns.fetch(:include_resulting_blending_event, true)
include_bottling_event = local_assigns.fetch(:include_bottling_event, true)
include_wine_profile = local_assigns.fetch(:include_wine_profile, true)
include_wine_batch_splits = local_assigns.fetch(:include_wine_batch_splits, true)

if include_intake &&
    wine_batch.intake_event.present?
  json.intake_event do
    json.partial! "intake_events/intake_event",
      intake_event: wine_batch.intake_event,
      include_wine_batch: false,
      include_vineyard_blocks: true
  end
end

if include_current_vessels
  json.current_vessels wine_batch.current_vessels do |vessel|
    json.partial! "vessels/vessel",
      vessel:,
      include_wine_batch: false
    json.utilized_quantity_liters vessel.utilized_quantity_liters
  end
end

# Show what blending event created this batch (if any)
if include_originating_blending_event &&
    wine_batch.originating_blending_event.present?
  json.originating_blending_event do
    json.partial! "blending_events/blending_event",
      blending_event: wine_batch.originating_blending_event,
      include_wine_batch: true,
      include_source_batches: true
  end

  # Show blend distribution
  blending_event = wine_batch.originating_blending_event
  contributions = blending_event.blending_event_batches.includes(:wine_batch)
  total_volume = blending_event.output_liters

  json.blend_distribution do
    json.breakdown contributions.map do |contribution|
      percentage = (contribution.source_volume_liters / total_volume * 100).round(2)
      {
        wine_batch_id: contribution.wine_batch_id,
        wine_batch_name: contribution.wine_batch.name,
        percentage: percentage,
        volume_liters: contribution.source_volume_liters
      }
    end

    json.formatted_string contributions.map do |contribution|
      percentage = (contribution.source_volume_liters / total_volume * 100).round
      "#{percentage}% #{contribution.wine_batch.name}"
    end.join(" ")
  end
end

# Show what blending event this batch was used in (if any)
if include_resulting_blending_event &&
    wine_batch.resulting_blending_event.present?
  json.resulting_blending_event do
    json.partial! "blending_events/blending_event",
      blending_event: wine_batch.resulting_blending_event,
      include_wine_batch: true,
      include_source_batches: true
  end
end

# Show splits where this batch is the source (splits FROM this batch)
if include_wine_batch_splits
  splits = wine_batch.wine_batch_splits.load
  if splits.any?
    json.wine_batch_splits splits do |split|
      json.partial! "wine_batch_splits/wine_batch_split",
        wine_batch_split: split,
        include_source_wine_batch: false,
        include_user: true,
        include_wine_batches: true
    end
  end
end

# Show the split that created this batch (if this batch was created FROM a split)
if include_wine_batch_splits &&
    wine_batch.wine_batch_split.present?
  json.created_from_split do
    json.partial! "wine_batch_splits/wine_batch_split",
      wine_batch_split: wine_batch.wine_batch_split,
      include_source_wine_batch: true,
      include_user: true,
      include_wine_batches: true
  end
end

if include_bottling_event
  json.bottling_events wine_batch.all_bottling_events do |bottling_event|
    json.id bottling_event.id
    json.name bottling_event.bottling_lot&.name || "Bottling Event #{bottling_event.id}"
    json.bottled_at bottling_event.bottled_at
    json.volume_loss bottling_event.volume_loss
    json.notes bottling_event.notes
    json.containers bottling_event.bottling_containers do |container|
      json.container_type container.container_type
      json.size container.size
      json.size_unit container.size_unit
      json.total_volume_liters container.total_volume_liters
      json.volume_unit container.volume_unit
      json.quantity container.quantity
    end
  end
end

if include_wine_profile &&
    wine_batch.wine_profile.present?
  json.wine_profile do
    json.partial! "wine_profiles/wine_profile",
      wine_profile: wine_batch.wine_profile
  end
end
