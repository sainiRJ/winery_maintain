json.extract! work_order,
  :id,
  :title,
  :description,
  :status,
  :completion_notes,
  :completion_notes_status

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :target_date, work_order.target_date, work_order.team
json.time_in_team_timezone :created_at, work_order.created_at, work_order.team
json.time_in_team_timezone :updated_at, work_order.updated_at, work_order.team
json.time_in_team_timezone :completion_notes_expires_at, work_order.completion_notes_expires_at, work_order.team
json.time_in_team_timezone :completion_date, work_order.completion_date, work_order.team

json.type work_order.type_key

# Add completion notes helper methods
json.can_edit_completion_notes work_order.can_edit_completion_notes?
json.can_submit_completion_notes work_order.can_submit_completion_notes?
json.completion_notes_submitted work_order.completion_notes_submitted?
json.draft_expired work_order.draft_expired?

json.creator do
  json.partial! "users/user",
    user: work_order.creator
end

if work_order.assignee.present?
  json.assignee do
    json.partial! "users/user",
      user: work_order.assignee
  end
end

if work_order.completer.present?
  json.completer do
    json.partial! "users/user",
      user: work_order.completer
  end
end

# Replace the attachments block with one that excludes sensory images
json.attachments work_order.work_order_attachments.reject { |a| a.caption&.start_with?("Sensory evaluation image") } do |attachment|
  json.id attachment.id
  json.file_type attachment.file_type
  json.caption attachment.caption
  json.version attachment.version
  json.file_url attachment.file_url
  json.thumbnail_url attachment.thumbnail_url
  json.expires_at attachment.url_expires_at
  json.original_filename attachment.original_filename
  json.file_size attachment.file_size
  json.content_type attachment.content_type
rescue => e
  Rails.logger.error "Error serializing attachment #{attachment.id}: #{e.message}"
  json.id attachment.id
  json.file_type attachment.file_type
  json.caption attachment.caption
  json.version attachment.version
  json.file_url nil
  json.thumbnail_url nil
  json.expires_at nil
  json.original_filename attachment.original_filename
  json.file_size attachment.file_size
  json.content_type attachment.content_type
  json.error "Failed to generate URLs"
end


if local_assigns.fetch(:include_workable, true)
  if work_order.workable_type == "WineBatch"
    json.wine_batch do
      json.partial! "wine_batches/wine_batch",
        wine_batch: work_order.workable,
        include_intake: false,
        include_current_vessels: false,
        include_originating_blending_event: false,
        include_resulting_blending_event: false,
        include_bottling_event: false,
        include_wine_profile: false
    end
  elsif work_order.workable_type == "VineyardBlock"
    json.vineyard_block do
      json.partial! "vineyard_blocks/vineyard_block",
        vineyard_block: work_order.workable
    end
  elsif work_order.workable_type == "Vessel"
    json.vessel do
      json.partial! "vessels/vessel",
        vessel: work_order.workable,
        include_wine_batch: false
    end
  end
end

if work_order.type_key == "measurement"
  json.required_measurements do
    json.array! work_order.details["required_measurements"]
  end
end

# If this is a completed measurement work order, include notes from the associated measurement
if work_order.type_key == "measurement" && work_order.status == "completed"
  json.measurement_notes work_order.try(:measurement)&.notes
end
if work_order.type_key == "additive_order"
  json.additives work_order.additives do |additive|
    json.id additive.id
    json.additive_type additive.additive_type
    json.additive_unit additive.additive_unit
    json.additive_amount additive.additive_amount
    json.status additive.status
  end
end

if work_order.type_key == "sensory_evaluation"
  # Include legacy details for backward compatibility
  json.details do
    json.smell work_order.details["smell"]
    json.taste work_order.details["taste"]
    json.appearance work_order.details["appearance"]
    json.touch work_order.details["touch"]
  end

  # Include new sensory evaluations with attachments
  json.sensory_evaluations work_order.sensory_evaluations.includes(:user, :sensory_evaluation_attachments) do |evaluation|
    json.id evaluation.id
    json.time_in_team_timezone :evaluated_at, evaluation.evaluated_at, evaluation.team
    json.notes evaluation.notes
    json.evaluations evaluation.evaluations
    json.time_in_team_timezone :created_at, evaluation.created_at, evaluation.team
    json.time_in_team_timezone :updated_at, evaluation.updated_at, evaluation.team

    json.user do
      json.partial! "users/user", user: evaluation.user
    end

    json.attachments evaluation.sensory_evaluation_attachments do |attachment|
      json.id attachment.id
      json.file_type attachment.file_type
      json.caption attachment.caption
      json.version attachment.version
      json.file_url attachment.file_url
      json.thumbnail_url attachment.thumbnail_url
      json.expires_at attachment.url_expires_at
      json.original_filename attachment.original_filename
      json.file_size attachment.file_size
      json.content_type attachment.content_type
    end
  end
end
if work_order.type_key == "transfer_wine_batch"
  json.transfer_type work_order.transfer_type
  json.fill_strategy work_order.fill_strategy
  json.total_input_volume work_order.total_input_volume_liters
  json.total_output_volume work_order.total_output_volume_liters
  json.volume_loss work_order.volume_loss
  json.notes work_order.notes

  json.source_vessels work_order.work_order_transfer_vessels.source.includes(:vessel) do |tv|
    json.id tv.vessel_id
    json.name tv.vessel.name
    json.location tv.vessel.location
    json.vessel_type tv.vessel.vessel_type
    json.utilization tv.volume_liters
    json.capacity_liters tv.vessel.capacity_liters
    json.current_utilization tv.vessel.utilized_quantity_liters || 0
    json.assigned_wine_batch tv.wine_batch_id
    json.final_utilization tv.final_utilization
    json.is_completed tv.is_completed
    if work_order.status == "completed"
      json.total_utilized_volume tv.vessel.utilized_quantity_liters || 0
    else 
      json.total_utilized_volume tv.volume_liters + tv.vessel.utilized_quantity_liters
    end
  end

  json.destination_vessels work_order.work_order_transfer_vessels.destination.includes(:vessel) do |tv|
    json.id tv.vessel_id
    json.name tv.vessel.name
    json.location tv.vessel.location
    json.vessel_type tv.vessel.vessel_type
    json.utilization tv.volume_liters
    json.capacity_liters tv.vessel.capacity_liters
    json.current_utilization tv.vessel.utilized_quantity_liters || 0
    json.is_completed tv.is_completed
    json.assigned_wine_batch tv.wine_batch_id
    json.final_utilization tv.final_utilization
    if work_order.status == "completed"
      json.total_utilized_volume tv.vessel.utilized_quantity_liters || 0
    else 
      json.total_utilized_volume tv.volume_liters + tv.vessel.utilized_quantity_liters
    end
  end

  json.temporary_vessels work_order.work_order_transfer_vessels.temporary.includes(:vessel) do |tv|
    json.id tv.vessel_id
    json.name tv.vessel.name
    json.location tv.vessel.location
    json.vessel_type tv.vessel.vessel_type
    json.utilization tv.volume_liters
    json.capacity_liters tv.vessel.capacity_liters
    json.current_utilization tv.vessel.utilized_quantity_liters || 0
    json.is_completed tv.is_completed
    json.assigned_wine_batch tv.wine_batch_id
    json.final_utilization tv.final_utilization
    if work_order.status == "completed"
      json.total_utilized_volume tv.vessel.utilized_quantity_liters || 0
    else 
      json.total_utilized_volume tv.volume_liters + tv.vessel.utilized_quantity_liters
    end
  end

  json.wine_batches work_order.work_order_wine_batches.includes(:wine_batch) do |wowb|
    json.partial! "wine_batches/wine_batch", wine_batch: wowb.wine_batch, include_intake: false, include_current_vessels: false, include_originating_blending_event: false, include_resulting_blending_event: false, include_bottling_event: false, include_wine_profile: false, include_wine_batch_splits: false
    json.future_state wowb.future_state
    json.old_state wowb.old_state
  end
end
