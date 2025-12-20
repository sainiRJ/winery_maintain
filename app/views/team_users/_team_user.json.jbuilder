json.user do
  json.extract! user,
    :id,
    :name,
    :email
end

# Allow role to be passed in directly or looked up from team context
json.role local_assigns.fetch(:role) { user.team_role(local_assigns.fetch(:team)) }
