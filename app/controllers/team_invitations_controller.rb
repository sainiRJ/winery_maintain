class TeamInvitationsController < ApplicationController
  before_action :set_team
  before_action :authorize_team_admin!

  def index
    @invitations = @team.team_invitations.pending.order(created_at: :desc)
    render json: @invitations.as_json(only: [ :id, :name, :email, :role, :status, :created_at ])
  end

  def destroy
    invitation = @team.team_invitations.find(params[:id])
    invitation.destroy
    head :no_content
  end

  private

  def set_team
    @team = current_user.teams.find(params[:team_id])
  end

  def authorize_team_admin!
    role = current_user.team_role(@team)
    unless role.in?(%w[owner admin])
      render json: { error: "Only team owners and admins can manage invitations" }, status: :forbidden
    end
  end
end
