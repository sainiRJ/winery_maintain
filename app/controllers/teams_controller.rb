class TeamsController < ApplicationController
  before_action :set_team, only: [ :show, :update, :destroy ]
  before_action :authorize_team_action!, only: [ :update, :destroy ]

  def index
    @teams = current_user.teams
    @teams = apply_sort(@teams)
    @teams = paginate(@teams)

    render :index
  end

  def show
    render :show
  end

  def create
    @team = Team.new(team_params)

    ActiveRecord::Base.transaction do
      if @team.save
        # Make the creator an owner of the team
        @team.team_memberships.create!(
          user: current_user,
          role: :owner
        )
        render :show, status: :created
      else
        render_validation_errors(@team)
      end
    end
  end

  def update
    if @team.update(team_params)
      render :show
    else
      render_validation_errors(@team)
    end
  end

  def destroy
    @team.destroy
    head :no_content
  end

  private

  def team_params
    params.require(:team).permit(:name)
  end

  def set_team
    @team = current_user.teams.find(params[:id])
  end

  def authorize_team_action!
    role = current_user.team_role(@team)
    unless role.in?(%w[owner admin])
      render json: { error: "Not authorized" }, status: :forbidden
    end
  end
end
