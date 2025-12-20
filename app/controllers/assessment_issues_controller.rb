class AssessmentIssuesController < ApplicationController
  before_action :set_team
  before_action :set_assessment_issue, only: [:update]
  before_action :authorize_team_member

  def create
    # Validate assessment exists and belongs to team
    assessment = find_assessment
    return unless assessment

    # Build issue params
    issue_params_hash = assessment_issue_params.to_h

    # Set required associations
    issue_params_hash[:assessment] = assessment
    
    # Find created_by_assessment (usually same as assessment, but can be different)
    created_by_assessment_id = issue_params_hash[:created_by_assessment_id] || assessment.id
    created_by_assessment = find_created_by_assessment(created_by_assessment_id)
    return unless created_by_assessment  # find_created_by_assessment handles error rendering
    
    issue_params_hash[:created_by_assessment] = created_by_assessment
    issue_params_hash[:issue_status] = "open"  # New issues are always open

    # Remove created_by_assessment_id from params (we set the association directly)
    issue_params_hash.delete(:created_by_assessment_id)

    # Create issue
    @assessment_issue = AssessmentIssue.new(issue_params_hash)

    if @assessment_issue.save
      # Status recalculation happens automatically via model callbacks
      render json: @assessment_issue.as_json, status: :created
    else
      render json: { errors: @assessment_issue.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def update
    # Validate assessment performing update exists and belongs to team
    updating_assessment = find_updating_assessment
    return unless updating_assessment

    # Validate action
    action = params[:assessment_issue][:action]
    unless %w[resolve supersede open].include?(action)
      render json: { errors: ["Invalid action. Must be 'resolve', 'supersede', or 'open'"] }, status: :bad_request
      return
    end

    # Validate issue is open (can't resolve/supersede already resolved issues)
    unless @assessment_issue.open?
      render json: { errors: ["Issue is not open and cannot be #{action}d"] }, status: :unprocessable_entity
      return
    end

    # Perform action
    case action
    when "resolve"
      resolution_evidence = params[:assessment_issue][:resolution_evidence]
      unless resolution_evidence.present?
        render json: { errors: ["resolution_evidence is required for resolve action"] }, status: :unprocessable_entity
        return
      end
      @assessment_issue.resolve!(
        updating_assessment,
        reason: "Issue resolved based on assessment evidence",
        evidence: resolution_evidence
      )
    when "supersede"
      resolution_evidence = params[:assessment_issue][:resolution_evidence]
      @assessment_issue.supersede!(
        updating_assessment,
        reason: "Issue superseded based on assessment evidence"
      )
    when "open"
      # No-op: issue stays open, just acknowledge
    end

    # Status recalculation happens automatically via model callbacks
    render json: @assessment_issue.as_json
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def authorize_team_member
    head :forbidden unless current_user&.member_of?(@team)
  end

  def set_assessment_issue
    @assessment_issue = AssessmentIssue.find(params[:id])
    
    # Verify issue's assessment belongs to team
    assessment = @assessment_issue.assessment
    case assessment.assessable_type
    when "WineBatch"
      wine_batch = @team.wine_batches.find_by(id: assessment.assessable_id)
      unless wine_batch
        render json: { errors: ["Assessment issue not found or does not belong to this team"] }, status: :not_found
        return
      end
    when "VineyardBlock"
      vineyard_block = @team.vineyard_blocks.find_by(id: assessment.assessable_id)
      unless vineyard_block
        render json: { errors: ["Assessment issue not found or does not belong to this team"] }, status: :not_found
        return
      end
    else
      render json: { errors: ["Invalid assessable type"] }, status: :not_found
      return
    end
  rescue ActiveRecord::RecordNotFound
    render json: { errors: ["Assessment issue not found"] }, status: :not_found
  end

  def find_assessment
    assessment_id = params[:assessment_issue][:assessment_id]
    unless assessment_id
      render json: { errors: ["assessment_id is required"] }, status: :bad_request
      return nil
    end
    
    assessment = Assessment.find_by(id: assessment_id)
    
    unless assessment
      render json: { errors: ["Assessment with id #{assessment_id} not found"] }, status: :not_found
      return nil
    end

    # Verify assessment belongs to team
    case assessment.assessable_type
    when "WineBatch"
      wine_batch = @team.wine_batches.find_by(id: assessment.assessable_id)
      unless wine_batch
        render json: { errors: ["Assessment does not belong to this team"] }, status: :not_found
        return nil
      end
    when "VineyardBlock"
      vineyard_block = @team.vineyard_blocks.find_by(id: assessment.assessable_id)
      unless vineyard_block
        render json: { errors: ["Assessment does not belong to this team"] }, status: :not_found
        return nil
      end
    else
      render json: { errors: ["Invalid assessable type"] }, status: :not_found
      return nil
    end

    assessment
  end

  def find_created_by_assessment(assessment_id)
    return nil unless assessment_id
    
    assessment = Assessment.find_by(id: assessment_id)
    unless assessment
      render json: { errors: ["created_by_assessment with id #{assessment_id} not found"] }, status: :not_found
      return nil
    end

    # Verify created_by_assessment belongs to team
    case assessment.assessable_type
    when "WineBatch"
      wine_batch = @team.wine_batches.find_by(id: assessment.assessable_id)
      unless wine_batch
        render json: { errors: ["created_by_assessment does not belong to this team"] }, status: :not_found
        return nil
      end
    when "VineyardBlock"
      vineyard_block = @team.vineyard_blocks.find_by(id: assessment.assessable_id)
      unless vineyard_block
        render json: { errors: ["created_by_assessment does not belong to this team"] }, status: :not_found
        return nil
      end
    else
      render json: { errors: ["Invalid assessable type"] }, status: :not_found
      return nil
    end

    assessment
  end

  def find_updating_assessment
    assessment_id = params[:assessment_issue][:assessment_id]
    unless assessment_id
      render json: { errors: ["assessment_id is required for update"] }, status: :bad_request
      return nil
    end

    assessment = Assessment.find_by(id: assessment_id)
    unless assessment
      render json: { errors: ["Assessment with id #{assessment_id} not found"] }, status: :not_found
      return nil
    end

    # Verify assessment belongs to team
    case assessment.assessable_type
    when "WineBatch"
      wine_batch = @team.wine_batches.find_by(id: assessment.assessable_id)
      unless wine_batch
        render json: { errors: ["Assessment does not belong to this team"] }, status: :not_found
        return nil
      end
    when "VineyardBlock"
      vineyard_block = @team.vineyard_blocks.find_by(id: assessment.assessable_id)
      unless vineyard_block
        render json: { errors: ["Assessment does not belong to this team"] }, status: :not_found
        return nil
      end
    else
      render json: { errors: ["Invalid assessable type"] }, status: :not_found
      return nil
    end

    assessment
  end

  def assessment_issue_params
    params.require(:assessment_issue).permit(
      :assessment_id,
      :created_by_assessment_id,
      :description,
      :severity,
      :resolution_evidence,
      :action
    )
  end
end

