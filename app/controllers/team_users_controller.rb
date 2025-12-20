class TeamUsersController < ApplicationController
  before_action :set_team
  before_action :set_user, only: [ :show ]
  before_action :authorize_team_member

  def index
    @users = @team.users
    @users = apply_sort(@users)
    @users = paginate(@users)
    render :index
  end

  def show
    render :show
  end

  def intake_events
    @intake_events = @user.intake_events.where(wine_batch: @team.wine_batches)
    @intake_events = apply_sort(@intake_events)
    @intake_events = paginate(@intake_events)
    render "intake_events/index"
  end

  def transfer_events
    @transfer_events = @user.transfer_events.where(wine_batch: @team.wine_batches)
    @transfer_events = apply_sort(@transfer_events)
    @transfer_events = paginate(@transfer_events)
    render "transfer_events/index"
  end

  def blending_events
    @blending_events = @user.blending_events.where(team: @team)
    @blending_events = apply_sort(@blending_events)
    @blending_events = paginate(@blending_events)
    render "blending_events/index"
  end

  def bottling_events
    @bottling_events = @user.bottling_events.where(bottling_lot: @team.bottling_lots)
    @bottling_events = apply_sort(@bottling_events)
    @bottling_events = paginate(@bottling_events)
    render "bottling_events/index"
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_user
    @user = @team.users.find(params[:id])
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end
end
