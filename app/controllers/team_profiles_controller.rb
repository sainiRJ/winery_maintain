class TeamProfilesController < ApplicationController
  before_action :set_team_profile, only: [:show, :update, :destroy]
  before_action :authorize_profile_access!, only: [:show, :update, :destroy]

  # GET /team_profiles/:id
  def show
    render json: {
      team_profile: @team_profile,
      completion_percentage: @team_profile.completion_percentage,
      section_status: @team_profile.section_completion_status,
      complete: @team_profile.complete?
    }
  end

  # GET /team_profiles/current
  def current
    # Get the first team the user is a member of
    # In a real implementation, you might want to get this from the request context
    team = current_user.teams.first
    
    unless team
      render json: { error: "No team found for user" }, status: :not_found
      return
    end
    
    team_profile = TeamProfile.find_or_create_by(team_id: team.id)
    
    render json: {
      team_profile: team_profile,
      completion_percentage: team_profile.completion_percentage,
      section_status: team_profile.section_completion_status,
      complete: team_profile.complete?
    }
  end

  # POST /team_profiles
  def create
    # Get the first team the user is a member of
    team = current_user.teams.first
    
    unless team
      render json: { error: "No team found for user" }, status: :not_found
      return
    end
    
    @team_profile = TeamProfile.new(team_profile_params)
    @team_profile.team_id = team.id

    if @team_profile.save
      render json: {
        team_profile: @team_profile,
        completion_percentage: @team_profile.completion_percentage,
        section_status: @team_profile.section_completion_status,
        complete: @team_profile.complete?
      }, status: :created
    else
      render_validation_errors(@team_profile)
    end
  end

  # PATCH /team_profiles/:id
  def update
    # CRITICAL: Use service layer for proper locking and deep copy
    # Direct update bypasses transaction/locking which causes data loss
    
    # Extract profile_data updates from params
    profile_data_updates = team_profile_params[:profile_data]
    
    if profile_data_updates.blank?
      # If no profile_data in params, use legacy direct update (for other fields)
      if @team_profile.update(team_profile_params)
        render json: {
          team_profile: @team_profile,
          completion_percentage: @team_profile.completion_percentage,
          section_status: @team_profile.section_completion_status,
          complete: @team_profile.complete?
        }
      else
        render_validation_errors(@team_profile)
      end
      return
    end
    
    # Update each section using service layer (with locking + deep copy)
    # TeamProfileService.update_section handles:
    # - Transaction wrapping
    # - Pessimistic locking (profile.lock!)
    # - Deep copy via section_data
    # - Merge logic to preserve existing sections
    all_success = true
    error_messages = []
    
    profile_data_updates.each do |section_key, section_data|
      result = TeamProfileService.update_section(
        @team_profile.team,
        section_key,
        section_data
      )
      
      unless result[:success]
        all_success = false
        error_messages << "#{section_key}: #{result[:error]}"
      end
    end
    
    if all_success
      @team_profile.reload
      render json: {
        team_profile: @team_profile,
        completion_percentage: @team_profile.completion_percentage,
        section_status: @team_profile.section_completion_status,
        complete: @team_profile.complete?
      }
    else
      render json: { errors: error_messages }, status: :unprocessable_entity
    end
  end

  # PATCH /team_profiles/:id/update_section
  def update_section
    section_key = params[:section_key]
    section_data = params[:section_data]
    
    if @team_profile.update_section_data(section_key, section_data)
      render json: {
        team_profile: @team_profile,
        completion_percentage: @team_profile.completion_percentage,
        section_status: @team_profile.section_completion_status,
        complete: @team_profile.complete?
      }
    else
      render_validation_errors(@team_profile)
    end
  end

  # DELETE /team_profiles/:id
  def destroy
    @team_profile.destroy
    head :no_content
  end

  # GET /team_profiles/completion_status
  def completion_status
    # Get the first team the user is a member of
    team = current_user.teams.first
    
    unless team
      render json: { error: "No team found for user" }, status: :not_found
      return
    end
    
    team_profile = TeamProfile.find_or_create_by(team_id: team.id)
    
    render json: {
      completion_percentage: team_profile.completion_percentage,
      section_status: team_profile.section_completion_status,
      complete: team_profile.complete?
    }
  end

  private

  def set_team_profile
    @team_profile = TeamProfile.find(params[:id])
  end

  def authorize_profile_access!
    unless current_user.member_of?(@team_profile.team) || 
           current_user.admin_of?(@team_profile.team)
      render json: { error: "Not authorized" }, status: :forbidden
    end
  end

  def team_profile_params
    params.require(:team_profile).permit(
      profile_data: {
        basic_info: {},
        location_terroir: {},
        winemaking_approach: {},
        processing_equipment: {},
        laboratory_testing: {},
        cap_management: {},
        transfer_movement: {},
        quality_control: {},
        production_details: {},
        assistance_priorities: {}
      }
    )
  end
end
