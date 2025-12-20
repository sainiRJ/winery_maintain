json.extract! measurement,
  :id,
  :team_id,
  :measurable_type,
  :measurable_id,
  :user_id,
  :work_order_id,
  :measurements,
  :notes

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :measured_at, measurement.measured_at, measurement.team
json.time_in_team_timezone :created_at, measurement.created_at, measurement.team
json.time_in_team_timezone :updated_at, measurement.updated_at, measurement.team

include_measurable = local_assigns.fetch(:include_measurable, true)
include_user = local_assigns.fetch(:include_user, true)
include_work_order = local_assigns.fetch(:include_work_order, true)

# Show measurable if present and allowed
if include_measurable && measurement.measurable.present?
  case measurement.measurable_type
  when "VineyardBlock"
    json.measurable do
      json.partial! "vineyard_blocks/vineyard_block", vineyard_block: measurement.measurable
    end
  when "WineBatch"
    json.measurable do
      json.partial! "wine_batches/wine_batch",
        wine_batch: measurement.measurable,
        include_intake: false,
        include_current_vessels: false,
        include_originating_blending_event: false,
        include_resulting_blending_event: false,
        include_bottling_event: false,
        include_wine_profile: false,
        include_wine_batch_splits: false
    end
  when "Vessel"
    json.measurable do
      json.partial! "vessels/vessel", vessel: measurement.measurable
    end
  end
end

# Always show user if allowed
if include_user
  json.user do
    json.partial! "users/user", user: measurement.user
  end
end

# Always show work_order if allowed and present
if include_work_order && measurement.work_order.present?
  json.work_order do
    json.partial! "work_orders/work_order",
      work_order: measurement.work_order,
      include_workable: false
  end
end
