class TeamMembershipsController < ApplicationController
  before_action :set_team
  before_action :authorize_membership_management!
  before_action :set_membership, only: [ :update, :destroy ]
  before_action :protect_last_owner!, only: [ :update, :destroy ]

  def create
    @membership = @team.team_memberships.build(create_membership_params)

    if @membership.save
      render "teams/show"
    else
      render_validation_errors(@membership)
    end
  end

  def update
    if @membership.update(update_membership_params)
      render "teams/show"
    else
      render_validation_errors(@membership)
    end
  end

  def destroy
    @membership.destroy
    render "teams/show"
  end

  private

  def set_team
    @team = current_user.teams.find(params[:team_id])
  end

  def set_membership
    @membership = @team.team_memberships.find(params[:id])
  end

  def create_membership_params
    params.require(:membership).permit(:user_id, :role)
  end

  def update_membership_params
    params.require(:membership).permit(:role)
  end

  def authorize_membership_management!
    role = current_user.team_role(@team)
    unless role == "owner"
      render json: { error: "Only team owners can manage memberships" },
        status: :forbidden
    end
  end

  # Prevent removing the last owner of a team
  def protect_last_owner!
    if @membership.owner? &&
       @team.team_memberships.where(role: :owner).count == 1
      render json: { error: "Cannot remove or demote the last owner of the team" },
        status: :unprocessable_entity
    end
  end
end
