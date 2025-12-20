json.paginated @users,
  partial: "team_users/team_user",
  as: :user,
  locals: { team: @team }
