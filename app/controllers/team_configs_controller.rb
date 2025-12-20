class TeamConfigsController < ApplicationController
  before_action :set_team
  before_action :authorize_team_admin

  def show
    render :show
  end

  def update
    if @team.ensure_config.update(team_config_params)
      render :show
    else
      render_validation_errors(@team.config)
    end
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def team_config_params
    params.require(:team_config).permit(
      :wine_batch_chat_system_prompt_override,
      :wine_batch_assessment_system_prompt_override,
      :vineyard_block_chat_system_prompt_override,
      :vineyard_block_assessment_system_prompt_override,
      :timezone
    )
  end

  def authorize_team_admin
    head :forbidden unless current_user.member_of?(@team)
  end
end
