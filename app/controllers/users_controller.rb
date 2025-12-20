class UsersController < ApplicationController
  def show
    render json: current_user
  end

  def update
    if current_user.update(user_params)
      render json: current_user
    else
      render json: { errors: current_user.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def create_with_team_membership
    ActiveRecord::Base.transaction do
      # Validate required parameters
      unless params[:name].present? && params[:email].present? && params[:teamId].present?
        return render json: { error: "Name, email, and team_id are required" }, status: :unprocessable_entity
      end

      # Check if user with email already exists
      existing_user = User.find_by(email: params[:email])
      if existing_user

        return render json: { message: "User is already associated in a team. Please use another email to proceed",
                              errors: [ "User is already associated in a team. Please use another email to proceed." ] }, status: :unprocessable_entity


        team = Team.find(params[:teamId])

        # Check if user is already a member
        if existing_user.member_of?(team)
          return render json: { error: "User is already a member of this team" }, status: :unprocessable_entity
        end

        membership = TeamMembership.create!(
          team: team,
          user: existing_user,
          role: params[:role] || "member"
        )

        render json: {
          user: existing_user.as_json(only: [ :id, :name, :email ]),
          membership: membership.as_json(only: [ :id, :team_id, :user_id, :role ])
        }, status: :created
      else
        team = Team.find(params[:teamId])
        role = params[:role] || "member"
        existing_invite = TeamInvitation.find_by(
          email: params[:email],
          team_id: team.id,
          role: role,
          status: "pending"
        )
        if existing_invite
          TeamInvitationMailer.invitation_email(existing_invite).deliver_now
          return render json: {
            message: "Invitation already exists and was resent to #{params[:email]}",
            invitation_id: existing_invite.id
          }, status: :ok
        end

        invitation = TeamInvitation.create!(
          name: params[:name],
          email: params[:email],
          team: team,
          role: role,
          status: "pending"
        )

        TeamInvitationMailer.invitation_email(invitation).deliver_now

        render json: {
          message: "Invitation sent to #{params[:email]}",
          invitation_id: invitation.id
        }, status: :created
      end
    end
  rescue ActiveRecord::RecordNotFound
    render json: { error: "Team not found" }, status: :not_found
  rescue => e
    Rails.logger.error("Error creating user with team membership: #{e.message}")
    Rails.logger.error(e.backtrace.join("\n"))
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def user_params
    params.require(:user).permit(:name, :email)
  end
end
