class WineProfilesController < ApplicationController
  before_action :set_team
  before_action :set_wine_profile,
    only: [ :show, :update, :destroy ]
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :create, :update, :destroy ]

  def index
    @wine_profiles = @team.wine_profiles
    @wine_profiles = apply_sort(@wine_profiles)
    @wine_profiles = paginate(@wine_profiles)

    render :index
  end

  def show
    render :show
  end

  def create
    @wine_profile = @team.wine_profiles.build(wine_profile_params)

    if @wine_profile.save
      render :show, status: :created
    else
      render_validation_errors(@wine_profile)
    end
  end

  def update
    if @wine_profile.update(wine_profile_params)
      render :show
    else
      render_validation_errors(@wine_profile)
    end
  end

  def destroy
    if @wine_profile.wine_batches.exists? || @wine_profile.bottling_lots.exists?
      render_error "Cannot delete profile while it's in use"
    else
      @wine_profile.destroy
      head :no_content
    end
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_wine_profile
    @wine_profile = @team.wine_profiles.find(params[:id])
  end

  def wine_profile_params
    permitted_params = params.require(:wine_profile).permit(
      :name,
      :description,
      :target_alcohol_percentage,
      :target_ph,
      :target_total_acidity_g_per_l,
      :target_residual_sugar_g_per_l,
      :target_tannin_level,
      :target_body,
      :target_oak_influence,
      :target_aging_months,
      custom_parameters: {}
    )

    [ :target_tannin_level, :target_aging_months, :target_case_production ].each do |field|
      permitted_params[field] = nil if permitted_params[field].blank?
    end

    permitted_params
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end
end
