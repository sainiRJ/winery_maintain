json.extract! transfer_event,
  :id,
  :input_liters,
  :output_liters,
  :volume_loss,
  :notes,
  :transfer_type,
  :fill_strategy

# Convert datetime fields from UTC to team timezone
# Get team from wine_batch (legacy) or first wine_batch from transfer_event_wine_batches
team = transfer_event.wine_batch&.team || transfer_event.wine_batches.first&.team
json.time_in_team_timezone :transferred_at, transfer_event.transferred_at, team
json.time_in_team_timezone :created_at, transfer_event.created_at, team
json.time_in_team_timezone :updated_at, transfer_event.updated_at, team

# Add work_order_id if it exists (for new transfers)
json.work_order_id transfer_event.work_order_id if transfer_event.respond_to?(:work_order_id)

# Include user data
include_user = local_assigns.fetch(:include_user, true)
if include_user
  json.user do
    json.partial! "users/user", user: transfer_event.user
  end
end

# Always send wine batches in array format for consistent frontend structure
if transfer_event.wine_batch.present? && transfer_event.transfer_event_wine_batches.empty?
  # Old structure: single wine batch with state at transfer level
  json.wine_batches do
    json.array! [transfer_event.wine_batch] do |wine_batch|
      json.partial! "wine_batches/wine_batch",
        wine_batch: wine_batch,
        include_intake: false,
        include_current_vessels: false,
        include_originating_blending_event: false,
        include_resulting_blending_event: false,
        include_bottling_event: false,
        include_wine_profile: false,
        include_wine_batch_splits: false
      # Use state from transfer level for old transfers
      json.old_state transfer_event.old_wine_batch_state
      json.new_state transfer_event.new_wine_batch_state
    end
  end
else
  # New structure: multiple wine batches with state at wine batch level
  json.wine_batches transfer_event.transfer_event_wine_batches do |tewb|
    json.partial! "wine_batches/wine_batch",
      wine_batch: tewb.wine_batch,
      include_intake: false,
      include_current_vessels: false,
      include_originating_blending_event: false,
      include_resulting_blending_event: false,
      include_bottling_event: false,
      include_wine_profile: false,
      include_wine_batch_splits: false
    # Use state from wine batch level for new transfers
    json.old_state tewb.old_state
    json.new_state tewb.new_state
  end
end

# Handle vessels for both old and new structures
if local_assigns.fetch(:include_source_vessels, true)
  if transfer_event.transfer_event_vessels.any?
    # New structure: use transfer_event_vessels with volume tracking
    json.source_vessels transfer_event.transfer_event_vessels.where(role: 'source') do |tev|
      json.partial! "vessels/vessel",
        vessel: tev.vessel,
        include_wine_batch: false
      json.transfer_volume_liters tev.transfer_volume_liters
      json.current_utilization_liters tev.vessel.current_utilization_liters
    end
  else
    # Old structure: use direct association (fallback)
    json.source_vessels transfer_event.source_vessels do |vessel|
      json.partial! "vessels/vessel",
        vessel: vessel,
        include_wine_batch: false
      json.transfer_volume_liters nil
      json.current_utilization_liters vessel.current_utilization_liters
    end
  end
end

if local_assigns.fetch(:include_destination_vessels, true)
  if transfer_event.transfer_event_vessels.any?
    # New structure: use transfer_event_vessels with volume tracking
    # For rack_and_return transfers, use 'temporary' role instead of 'destination'
    role = transfer_event.transfer_type == 'rack_and_return' ? 'temporary' : 'destination'
    json.destination_vessels transfer_event.transfer_event_vessels.where(role: role) do |tev|
      json.partial! "vessels/vessel",
        vessel: tev.vessel,
        include_wine_batch: false
      json.transfer_volume_liters tev.transfer_volume_liters
      json.current_utilization_liters tev.vessel.current_utilization_liters
    end
  else
    # Old structure: use direct association (fallback)
    json.destination_vessels transfer_event.destination_vessels do |vessel|
      json.partial! "vessels/vessel",
        vessel: vessel,
        include_wine_batch: false
      json.transfer_volume_liters nil
      json.current_utilization_liters vessel.current_utilization_liters
    end
  end
end
