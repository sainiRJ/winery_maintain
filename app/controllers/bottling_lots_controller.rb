class BottlingLotsController < ApplicationController
  before_action :set_team
  before_action :set_bottling_lot,
    only: [ :show, :update, :destroy ]
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :update, :destroy ]

  def index
    @bottling_lots = @team.bottling_lots
    @bottling_lots = @bottling_lots.where(wine_profile_id: params[:wine_profile_id]) if params[:wine_profile_id]
    @bottling_lots = apply_sort(@bottling_lots)
    @bottling_lots = paginate(@bottling_lots)

    render :index
  end

  def show
    render :show
  end

  def update
    if @bottling_lot.update(bottling_lot_params)
      render :show
    else
      render_validation_errors(@bottling_lot)
    end
  end

  def destroy
    @bottling_lot.destroy
    head :no_content
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_bottling_lot
    @bottling_lot = @team.bottling_lots.find(params[:id])
  end

  def bottling_lot_params
    params.require(:bottling_lot).permit(
      :name,
      :bottle_capacity_ml,
      :bottle_count,
      :bottled_at
    )
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end
end
