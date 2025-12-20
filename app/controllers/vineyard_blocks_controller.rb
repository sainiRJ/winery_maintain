class VineyardBlocksController < ApplicationController
  before_action :set_team
  before_action :set_vineyard_block,
    only: [ :show, :update, :destroy, :trigger_assessment, :active_issues, :issue_history ]
  skip_before_action :authenticate_request!, only: [ :trigger_assessment ]
  before_action :allow_scheduled_access!, only: [ :trigger_assessment ]
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :create, :update, :destroy ]

  def index
    @vineyard_blocks = @team.vineyard_blocks
    @vineyard_blocks = apply_sort(@vineyard_blocks)
    @vineyard_blocks = paginate(@vineyard_blocks)

    render :index
  end


  def show
    render :show
  end

  def create
  vineyard_number = params.dig(:vineyard_block, :vineyard_number)&.to_i || 1
  created_blocks = []

  vineyard_number.times do |index|
    block_params = vineyard_block_params

    # Append index to name if multiple are created
    if vineyard_number > 1 && block_params[:name].present?
      block_params[:name] = "#{block_params[:name]} - #{index + 1}"
    end

    vineyard_block = @team.vineyard_blocks.build(block_params)

    if vineyard_block.save
      created_blocks << vineyard_block
    else
      # Rollback previously created vineyard blocks
      created_blocks.each(&:destroy)
      render json: vineyard_block.errors, status: :unprocessable_entity
      return
    end
  end

  if created_blocks.length == 1
    @vineyard_block = created_blocks.first
    render :show, status: :created
  else
    # Convert timestamps in as_json response
    vineyard_blocks_json = created_blocks.map do |block|
      block_json = block.as_json
      block_json["created_at"] = convert_utc_to_team_timezone(block.created_at, @team) if block_json["created_at"]
      block_json["updated_at"] = convert_utc_to_team_timezone(block.updated_at, @team) if block_json["updated_at"]
      block_json
    end
    render json: {
      vineyard_blocks: vineyard_blocks_json,
      count: created_blocks.length
    }, status: :created
  end
end


  def update
    if @vineyard_block.update(vineyard_block_params)
      render :show
    else
      render json: @vineyard_block.errors, status: :unprocessable_entity
    end
  end

  def destroy
    @vineyard_block.destroy
    head :no_content
  end

  def trigger_assessment
    # set_team and set_vineyard_block already run
    trigger_timestamp = Time.current
    triggering_model = self.class.name # VineyardBlocksController
    triggering_model_id = @vineyard_block.id
    triggering_user_id = current_user&.id

    Rails.logger.info("=" * 80)
    Rails.logger.info("[ASSESSMENT TRIGGER] Manual Vineyard Block Assessment Triggered")
    Rails.logger.info("  Triggering Model: #{triggering_model} (ID: #{triggering_model_id})")
    Rails.logger.info("  Triggering User ID: #{triggering_user_id || 'nil'}")
    Rails.logger.info("  Timestamp: #{trigger_timestamp.iso8601(6)}")
    Rails.logger.info("=" * 80)

    # Use the shared enqueue method with locking
    # This ensures consistent behavior with automatic triggers
    if @vineyard_block.send(:enqueue_vineyard_block_assessment_with_lock,
      vineyard_block: @vineyard_block,
      triggering_model: triggering_model,
      triggering_model_id: triggering_model_id,
      triggering_user_id: triggering_user_id,
      trigger_timestamp: trigger_timestamp
    )
      render json: { message: "Assessment triggered for vineyard block." }, status: :accepted
    else
      render json: { message: "Assessment already being processed for this vineyard block." }, status: :conflict
    end
  rescue => e
    Rails.logger.error("[ASSESSMENT TRIGGER] Error in manual trigger_assessment for vineyard block #{@vineyard_block.id}: #{e.message}")
    render json: { errors: [e.message] }, status: :internal_server_error
  end

  def active_issues
    # Get open issues for this vineyard block
    open_issues = @vineyard_block.assessment_issues
      .open
      .includes(:created_by_assessment)
      .order(created_at: :desc)
    
    # Format issues for frontend
    formatted_issues = open_issues.map do |issue|
      {
        id: issue.id,
        description: issue.description,
        severity: issue.severity,
        status: issue.issue_status,
        created_at: convert_utc_to_team_timezone(issue.created_at, @team),
        created_by_assessment: issue.created_by_assessment&.id,
        created_by_assessment_date: convert_utc_to_team_timezone(issue.created_by_assessment&.assessed_at, @team)
      }
    end

    render json: {
      vineyard_block_id: @vineyard_block.id,
      vineyard_block_name: @vineyard_block.name,
      issues: formatted_issues,
      total_count: formatted_issues.count,
      urgent_count: formatted_issues.count { |issue| issue[:severity] == "urgent" },
      attention_count: formatted_issues.count { |issue| issue[:severity] == "attention" },
      low_count: formatted_issues.count { |issue| issue[:severity] == "low" }
    }
  end

  # New action to get vineyard block alerts
  def alerts
    # Get vineyard blocks that have urgent or attention assessments
    # Use joins to get the latest assessment for each vineyard block
    @alerts = @team.vineyard_blocks
      .joins(:assessments)
      .where(assessments: { status: [ "urgent", "attention" ] })
      .where(
        "assessments.id = (
          SELECT id FROM assessments a2
          WHERE a2.assessable_type = 'VineyardBlock' AND a2.assessable_id = vineyard_blocks.id
          ORDER BY a2.assessed_at DESC
          LIMIT 1
        )"
      )
      .order(Arel.sql("CASE WHEN assessments.status = 'urgent' THEN 0 ELSE 1 END"))
      .order("assessments.assessed_at DESC")

    # Format the response to match wine batch alerts structure
    batch_summaries = @alerts.map do |block|
      assessment = block.assessment
      {
        batch_id: block.id,
        batch_name: block.name,
        summary: assessment.content,
        status: assessment.status,
        assessed_at: convert_utc_to_team_timezone(assessment.assessed_at, @team),
        type: "vineyard_block"
      }
    end

    summary = {
      total_count: @alerts.size,
      urgent_count: @alerts.count { |block| block.assessment.status == "urgent" },
      attention_count: @alerts.count { |block| block.assessment.status == "attention" },
      overall_summary: "Active monitoring required for #{@alerts.size} vineyard block(s) with alerts.",
      batch_summaries: batch_summaries
    }

    render json: summary
  end

  def issue_history
    # Get complete issue history for this vineyard block
    issue_history_data = @vineyard_block.issue_history
    
    render json: {
      vineyard_block_id: @vineyard_block.id,
      vineyard_block_name: @vineyard_block.name,
      **issue_history_data
    }
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_vineyard_block
    @vineyard_block = @team.vineyard_blocks.find(params[:id])
  end

  def vineyard_block_params
    params.require(:vineyard_block).permit(
      :name,
      :variety,
      :grower,
      :vine_spacing,
      :trellis_system,
      :sub_ava,
      :micro_ava,
      :soil_type,
      :average_vigor,
      :additional_notes,
      :zipcode,
      :vine_clone,
      :rootstock,
      :vineyard_age
    )
  end

  def authorize_team_member
    # Allow API key authenticated requests to bypass team member check
    return if @api_key_authenticated
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end

  def allow_scheduled_access!
    # Check for API key first
    api_key = request.headers["X-Api-Key"]
    expected_key = ENV["SCHEDULE_API_KEY"]

    if expected_key.present? && ActiveSupport::SecurityUtils.secure_compare(api_key.to_s, expected_key)
      # For API key auth, we need to skip the authorize_team_member check
      # by setting a flag that authorize_team_member can check
      @api_key_authenticated = true
      return # API key is valid
    end

    # If no valid API key, try JWT authentication
    begin
      authenticate_request!
    rescue
      render json: { errors: [ "Unauthorized" ] }, status: :unauthorized
    end
  end
end
