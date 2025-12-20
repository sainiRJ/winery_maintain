json.extract! blending_draft,
  :id,
  :new_blend_name,
  :new_blend_vintage,
  :new_state,
  :notes,
  :target_volume_liters,
  :current_step,
  :is_draft

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :blend_date_time, blending_draft.blend_date_time, blending_draft.team
json.time_in_team_timezone :created_at, blending_draft.created_at, blending_draft.team
json.time_in_team_timezone :updated_at, blending_draft.updated_at, blending_draft.team

if local_assigns.fetch(:include_user, true)
  json.user do
    json.extract! blending_draft.user,
      :id,
      :name,
      :email
  end
end

if local_assigns.fetch(:include_wine_profile, true) && blending_draft.wine_profile.present?
  json.wine_profile do
    json.extract! blending_draft.wine_profile,
      :id,
      :name,
      :description
  end
end

if local_assigns.fetch(:include_source_batches, true)
  json.source_batches blending_draft.source_wine_batches do |batch|
    json.partial! "wine_batches/wine_batch",
      wine_batch: batch,
      include_intake: false,
      include_current_vessels: true,
      include_originating_blending_event: false,
      include_resulting_blending_event: false,
      include_bottling_event: false,
      include_wine_profile: false,
      include_wine_batch_splits: false
  end
end

if local_assigns.fetch(:include_trial_options, true)
  json.trial_options blending_draft.trial_options.order(:option_number) do |option|
    json.extract! option,
      :id,
      :option_number,
      :notes,
      :selected_option,
      :created_at,
      :updated_at

    json.percentages option.trial_percentages.includes(:wine_batch) do |tp|
      json.wine_batch do
        json.partial! "wine_batches/wine_batch",
          wine_batch: tp.wine_batch,
          include_intake: false,
          include_current_vessels: false,
          include_originating_blending_event: false,
          include_resulting_blending_event: false,
          include_bottling_event: false,
          include_wine_profile: false,
          include_wine_batch_splits: false
      end
      json.percentage tp.percentage.to_f
    end
  end
end

if local_assigns.fetch(:include_vessels, true)
  json.source_vessels blending_draft.source_vessels.includes(:vessel) do |source_vessel|
    json.partial! "vessels/vessel", vessel: source_vessel.vessel
    json.blend_amount_liters source_vessel.blend_amount_liters
  end

  json.destination_vessels blending_draft.destination_vessels.includes(:vessel) do |dest_vessel|
    json.partial! "vessels/vessel", vessel: dest_vessel.vessel
    json.blend_amount_liters dest_vessel.blend_amount_liters
  end
end

if local_assigns.fetch(:include_attachments, true)
  json.attachments blending_draft.attachments do |attachment|
    json.extract! attachment,
      :id,
      :file_type,
      :caption,
      :version,
      :created_at,
      :updated_at
    json.original_filename attachment.original_filename
    json.file_size attachment.file_size
    json.content_type attachment.content_type
    json.file_url attachment.file_url
    json.thumbnail_url attachment.thumbnail_url if attachment.file_type == "photo"
  end
end

# Calculate and include max blend amount
json.max_blend_amount blending_draft.max_blend_amount

# Calculate volume summary if target volume is set
if blending_draft.target_volume_liters.present? && blending_draft.target_volume_liters > 0
  target_volume = blending_draft.target_volume_liters
  json.volume_summary do
    json.total_expected_volume_liters target_volume
    json.total_expected_volume_gallons (target_volume * 0.264172).round(2)
    json.total_9l_cases (target_volume / 9.0).floor
    json.total_750ml_bottles (target_volume / 0.75).floor
  end
end



