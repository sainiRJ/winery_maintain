class AssessmentsController < ApplicationController
  before_action :set_team
  before_action :set_assessment, only: [:update]
  before_action :authorize_team_member

  def index
    # Validate required parameters
    assessable_type = params[:assessable_type]
    assessable_id = params[:assessable_id]
    
    unless assessable_type.present? && assessable_id.present?
      render json: { errors: ["assessable_type and assessable_id are required"] }, status: :bad_request
      return
    end
    
    # Find and validate assessable belongs to team
    assessable = find_assessable_for_index(assessable_type, assessable_id)
    return unless assessable
    
    # Get limit parameter (optional, default: no limit)
    limit = params[:limit]&.to_i
    limit = nil if limit && limit <= 0  # Ignore invalid limits
    
    # Get order parameter (optional, default: "asc" for chronological order)
    # "asc" = oldest first (for assessment history/chronological flow)
    # "desc" = newest first (for getting most recent assessments)
    order_param = params[:order]&.downcase || "asc"
    unless ["asc", "desc"].include?(order_param)
      render json: { errors: ["Invalid order parameter. Must be 'asc' or 'desc'"] }, status: :bad_request
      return
    end
    
    # Fetch assessments ordered by assessed_at (ascending for chronological, descending for most recent)
    assessments = assessable.assessments
      .order(assessed_at: order_param.to_sym)
    
    # Apply limit if provided
    assessments = assessments.limit(limit) if limit
    
    # Build response with all fields including previous_assessment_id
    assessments_data = assessments.map do |assessment|
      {
        id: assessment.id,
        assessable_type: assessment.assessable_type,
        assessable_id: assessment.assessable_id,
        content: assessment.content,
        status: assessment.status,
        assessed_at: convert_utc_to_team_timezone(assessment.assessed_at, @team),
        previous_assessment_id: assessment.previous_assessment_id,
        user_id: assessment.user_id,
        created_at: convert_utc_to_team_timezone(assessment.created_at, @team),
        updated_at: convert_utc_to_team_timezone(assessment.updated_at, @team)
      }
    end
    
    render json: assessments_data
  end

  def create
    # Validate assessable exists and belongs to team
    assessable = find_assessable
    return unless assessable

    # Build assessment params
    assessment_params_hash = assessment_params.to_h

    # Handle assessed_at: convert from team timezone to UTC if provided
    if assessment_params_hash[:assessed_at].present?
      assessed_at_string = assessment_params_hash[:assessed_at]
      begin
        # Parse ISO datetime string (expected in team timezone)
        assessed_at_time = Time.parse(assessed_at_string)
        # Convert to UTC for storage (Rails will handle timezone conversion)
        assessment_params_hash[:assessed_at] = assessed_at_time.utc
      rescue ArgumentError => e
        render json: { errors: ["Invalid assessed_at format: #{e.message}"] }, status: :unprocessable_entity
        return
      end
    else
      # Use current time if not provided
      assessment_params_hash[:assessed_at] = Time.current
    end

    # Find previous assessment if previous_assessment_id is provided
    if assessment_params_hash[:previous_assessment_id].present?
      # Verify previous assessment belongs to the same assessable
      previous_assessment = assessable.assessments.find_by(id: assessment_params_hash[:previous_assessment_id])
      assessment_params_hash[:previous_assessment_id] = previous_assessment&.id
    else
      # Auto-find previous assessment if not provided (matching service behavior)
      previous_assessment = assessable.assessments.recent.first
      assessment_params_hash[:previous_assessment_id] = previous_assessment&.id
    end

    # Set assessable (assessments belong to assessable, not team)
    assessment_params_hash[:assessable] = assessable

    # Set user if provided
    if assessment_params_hash[:user_id].present?
      user = @team.users.find_by(id: assessment_params_hash[:user_id])
      assessment_params_hash[:user_id] = user&.id
    end

    # Create assessment through assessable (polymorphic association)
    @assessment = assessable.assessments.build(assessment_params_hash)

    if @assessment.save
      # Convert assessed_at back to team timezone for response
      response_data = @assessment.as_json
      response_data[:assessed_at] = convert_utc_to_team_timezone(@assessment.assessed_at, @team) if @assessment.assessed_at
      render json: response_data, status: :created
    else
      render json: { errors: @assessment.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def update
    # Only allow status update (matching Python implementation)
    if params[:assessment][:status].present?
      if @assessment.update(status: params[:assessment][:status])
        # Convert assessed_at back to team timezone for response
        response_data = @assessment.as_json
        response_data[:assessed_at] = convert_utc_to_team_timezone(@assessment.assessed_at, @team) if @assessment.assessed_at
        render json: response_data
      else
        render json: { errors: @assessment.errors.full_messages }, status: :unprocessable_entity
      end
    else
      render json: { errors: ["Status is required for update"] }, status: :unprocessable_entity
    end
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def authorize_team_member
    head :forbidden unless current_user&.member_of?(@team)
  end

  def set_assessment
    # Assessments belong to assessable (polymorphic), so find assessment and verify it belongs to team
    @assessment = Assessment.find(params[:id])
    
    # Verify assessable belongs to team
    case @assessment.assessable_type
    when "WineBatch"
      wine_batch = @team.wine_batches.find_by(id: @assessment.assessable_id)
      unless wine_batch
        render json: { errors: ["Assessment not found or does not belong to this team"] }, status: :not_found
        return
      end
    when "VineyardBlock"
      vineyard_block = @team.vineyard_blocks.find_by(id: @assessment.assessable_id)
      unless vineyard_block
        render json: { errors: ["Assessment not found or does not belong to this team"] }, status: :not_found
        return
      end
    else
      render json: { errors: ["Invalid assessable type"] }, status: :not_found
      return
    end
  rescue ActiveRecord::RecordNotFound
    render json: { errors: ["Assessment not found"] }, status: :not_found
  end

  def find_assessable_for_index(assessable_type, assessable_id)
    case assessable_type
    when "WineBatch"
      assessable = @team.wine_batches.find_by(id: assessable_id)
      unless assessable
        render json: { errors: ["WineBatch with id #{assessable_id} not found"] }, status: :not_found
        return nil
      end
      assessable
    when "VineyardBlock"
      assessable = @team.vineyard_blocks.find_by(id: assessable_id)
      unless assessable
        render json: { errors: ["VineyardBlock with id #{assessable_id} not found"] }, status: :not_found
        return nil
      end
      assessable
    else
      render json: { errors: ["Invalid assessable_type: #{assessable_type}. Must be 'WineBatch' or 'VineyardBlock'"] }, status: :bad_request
      nil
    end
  end

  def find_assessable
    assessable_type = params[:assessment][:assessable_type]
    assessable_id = params[:assessment][:assessable_id]

    case assessable_type
    when "WineBatch"
      assessable = @team.wine_batches.find_by(id: assessable_id)
      unless assessable
        render json: { errors: ["WineBatch with id #{assessable_id} not found"] }, status: :not_found
        return nil
      end
      assessable
    when "VineyardBlock"
      assessable = @team.vineyard_blocks.find_by(id: assessable_id)
      unless assessable
        render json: { errors: ["VineyardBlock with id #{assessable_id} not found"] }, status: :not_found
        return nil
      end
      assessable
    else
      render json: { errors: ["Invalid assessable_type: #{assessable_type}. Must be 'WineBatch' or 'VineyardBlock'"] }, status: :unprocessable_entity
      nil
    end
  end

  def assessment_params
    params.require(:assessment).permit(
      :assessable_type,
      :assessable_id,
      :content,
      :status,
      :assessed_at,
      :previous_assessment_id,
      :user_id
    )
  end
end

