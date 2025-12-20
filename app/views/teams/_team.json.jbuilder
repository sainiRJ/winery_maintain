json.extract! team,
  :id,
  :name,
  :created_at,
  :updated_at

json.members team.team_memberships do |membership|
  json.partial! "team_users/team_user",
    user: membership.user,
    role: membership.role
end
