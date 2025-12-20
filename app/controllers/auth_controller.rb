class AuthController < ApplicationController
  skip_authentication only: [ :create ]

  def create
    auth = AuthService.new
    result = auth.authenticate(
      params.require(:provider),
      params.require(:code),
    )

    if result.success?
      user = result.user
      # Handle team invitation if team_id is provided
      if params[:team_id].present?
        handle_team_invitation(user, params[:team_id])
      end

      token = JwtService.generate_token(user)
      render json: { token: token }
    else
      render json: { error: result.error }, status: :unauthorized
    end
  end

  private

  def handle_team_invitation(user, team_id)
    invitation = TeamInvitation.pending.for_email(user.email).for_team(team_id).first

    if invitation
      TeamMembership.create!(
        team_id: team_id,
        user: user,
        role: invitation.role
      )

      invitation.update!(status: :accepted)

      team = Team.find_by(id: team_id)
      if team
        owners = team.team_memberships.where(role: "owner").includes(:user).map(&:user)
        Rails.logger.info("Notifying owners: #{owners.map(&:email).inspect}")
        owners.each do |owner|
          TeamInvitationMailer.member_joined_notification(owner, user, team).deliver_now
        end
      end
    end
  end
end
