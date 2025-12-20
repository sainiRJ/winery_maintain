json.extract! vineyard_block,
  :id,
  :name,
  :variety,
  :grower,
  :vine_spacing,
  :trellis_system,
  :sub_ava,
  :micro_ava,
  :soil_type,
  :average_vigor,
  :additional_notes,
  :zipcode,
  :vine_clone,
  :rootstock,
  :vineyard_age

# Convert datetime fields from UTC to team timezone
json.time_in_team_timezone :created_at, vineyard_block.created_at, vineyard_block.team
json.time_in_team_timezone :updated_at, vineyard_block.updated_at, vineyard_block.team

# Ensure assessment data is present
if vineyard_block.assessment.present?
  json.assessment do
    json.status vineyard_block.assessment.status
    json.content vineyard_block.assessment.content
    json.time_in_team_timezone :assessed_at, vineyard_block.assessment.assessed_at, vineyard_block.team
    json.user_id vineyard_block.assessment.user_id
    json.previous_assessment_id vineyard_block.assessment.previous_assessment_id
  end
end
