class SensoryEvaluationsController < ApplicationController
  before_action :set_team
  before_action :set_sensory_evaluation, only: [ :show, :update, :destroy, :destroy_attachment ]

  def index
    @sensory_evaluations = @team.sensory_evaluations
      .includes(:evaluable, :user, :work_order)
      .order(evaluated_at: :desc)

    # Filter by evaluable if parameters are provided
    if params[:evaluable_type].present? && params[:evaluable_id].present?
      @sensory_evaluations = @sensory_evaluations.where(
        evaluable_type: params[:evaluable_type],
        evaluable_id: params[:evaluable_id]
      )
      # Set @wine_batch if filtering by WineBatch
      if params[:evaluable_type] == "WineBatch"
        @wine_batch = @team.wine_batches.find(params[:evaluable_id])
      end
    # Support wine_batch_id param for convenience
    elsif params[:wine_batch_id].present?
      @wine_batch = @team.wine_batches.find(params[:wine_batch_id])
      @sensory_evaluations = @sensory_evaluations.where(
        evaluable_type: "WineBatch",
        evaluable_id: params[:wine_batch_id]
      )
    end

    # Include source wine batch sensory evaluations if fetching for a wine batch with a source
    if @wine_batch.present? && @wine_batch.source_wine_batch.present?
      source_batch = @wine_batch.source_wine_batch
      source_evaluations = @team.sensory_evaluations
        .where(evaluable_type: "WineBatch", evaluable_id: source_batch.id)
        .includes(:evaluable, :user, :work_order)
        .order(evaluated_at: :desc)
      
      # Combine with main evaluations
      @sensory_evaluations = @sensory_evaluations.or(source_evaluations).order(evaluated_at: :desc)
    end

    # Build JSON response with proper attachment serialization
    json_result = @sensory_evaluations.as_json(include: [ :evaluable, :user, :work_order ])

    # Add properly serialized attachments and convert datetime fields to team timezone
    json_result.each_with_index do |evaluation, index|
      sensory_eval = @sensory_evaluations[index]
      evaluation[:sensory_evaluation_attachments] = sensory_eval.sensory_evaluation_attachments.map(&:as_json)
      # Convert datetime fields from UTC to team timezone
      evaluation[:evaluated_at] = convert_utc_to_team_timezone(evaluation[:evaluated_at], @team) if evaluation[:evaluated_at]
      evaluation[:created_at] = convert_utc_to_team_timezone(evaluation[:created_at], @team) if evaluation[:created_at]
      evaluation[:updated_at] = convert_utc_to_team_timezone(evaluation[:updated_at], @team) if evaluation[:updated_at]
    end

    render json: json_result
  end

  def show
    Rails.logger.info "=== SensoryEvaluationsController#show called ==="
    Rails.logger.info "Team ID: #{params[:team_id]}"
    Rails.logger.info "Sensory Evaluation ID: #{params[:id]}"
    Rails.logger.info "User ID: #{current_user.id}"
    Rails.logger.info "Sensory evaluation attachments count: #{@sensory_evaluation.sensory_evaluation_attachments.count}"

    # Log each attachment before serialization
    @sensory_evaluation.sensory_evaluation_attachments.each do |attachment|
      Rails.logger.info "Attachment #{attachment.id}: file attached = #{attachment.file.attached?}"
    end

    # Build JSON response with manual attachment serialization
    json_result = {
      id: @sensory_evaluation.id,
      team_id: @sensory_evaluation.team_id,
      user_id: @sensory_evaluation.user_id,
      work_order_id: @sensory_evaluation.work_order_id,
      evaluable_type: @sensory_evaluation.evaluable_type,
      evaluable_id: @sensory_evaluation.evaluable_id,
      evaluated_at: convert_utc_to_team_timezone(@sensory_evaluation.evaluated_at, @team),
      notes: @sensory_evaluation.notes,
      evaluations: @sensory_evaluation.evaluations,
      created_at: convert_utc_to_team_timezone(@sensory_evaluation.created_at, @team),
      updated_at: convert_utc_to_team_timezone(@sensory_evaluation.updated_at, @team),
      evaluable: @sensory_evaluation.evaluable.as_json,
      user: @sensory_evaluation.user.as_json,
      sensory_evaluation_attachments: @sensory_evaluation.sensory_evaluation_attachments.map do |attachment|
        attachment_json = attachment.as_json
        Rails.logger.info "Attachment #{attachment.id} as_json: #{attachment_json}"
        attachment_json
      end
    }

    Rails.logger.info "Final JSON keys: #{json_result.keys}"
    Rails.logger.info "Attachments in JSON: #{json_result[:sensory_evaluation_attachments]&.map { |a| a[:id] }}"
    Rails.logger.info "First attachment file_url: #{json_result[:sensory_evaluation_attachments]&.first&.dig(:file_url)}"
    Rails.logger.info "First attachment thumbnail_url: #{json_result[:sensory_evaluation_attachments]&.first&.dig(:thumbnail_url)}"
    Rails.logger.info "Full attachments JSON: #{json_result[:sensory_evaluation_attachments]}"

    render json: json_result
  end

  def create
    Rails.logger.info "=== Sensory Evaluation Create Started ==="
    Rails.logger.info "Raw params: #{params[:sensory_evaluation]}"

    # Build the sensory evaluation with nested attributes
    @sensory_evaluation = @team.sensory_evaluations.build(sensory_evaluation_params)
    @sensory_evaluation.user = current_user

    Rails.logger.info "Built sensory evaluation: #{@sensory_evaluation.attributes}"
    Rails.logger.info "Sensory evaluation valid? #{@sensory_evaluation.valid?}"
    Rails.logger.info "Sensory evaluation errors: #{@sensory_evaluation.errors.full_messages}" unless @sensory_evaluation.valid?

    if @sensory_evaluation.save
      Rails.logger.info "Sensory evaluation saved successfully with ID: #{@sensory_evaluation.id}"
      Rails.logger.info "=== Sensory Evaluation Create Completed Successfully ==="

      # Build JSON response with proper attachment serialization
      json_result = @sensory_evaluation.as_json(include: [ :evaluable, :user ])
      json_result[:sensory_evaluation_attachments] = @sensory_evaluation.sensory_evaluation_attachments.map(&:as_json)
      # Convert datetime fields from UTC to team timezone
      json_result[:evaluated_at] = convert_utc_to_team_timezone(json_result[:evaluated_at], @team) if json_result[:evaluated_at]
      json_result[:created_at] = convert_utc_to_team_timezone(json_result[:created_at], @team) if json_result[:created_at]
      json_result[:updated_at] = convert_utc_to_team_timezone(json_result[:updated_at], @team) if json_result[:updated_at]

      render json: json_result, status: :created
    else
      Rails.logger.error "Failed to save sensory evaluation: #{@sensory_evaluation.errors.full_messages}"
      Rails.logger.info "=== Sensory Evaluation Create Failed ==="
      render json: { errors: @sensory_evaluation.errors }, status: :unprocessable_entity
    end
  end

  def update
    Rails.logger.info "=== Sensory Evaluation Update Started ==="
    Rails.logger.info "Raw params: #{params[:sensory_evaluation]}"

    if @sensory_evaluation.update(sensory_evaluation_params)
      Rails.logger.info "Sensory evaluation updated successfully with ID: #{@sensory_evaluation.id}"
      Rails.logger.info "=== Sensory Evaluation Update Completed Successfully ==="

      # Build JSON response with proper attachment serialization
      json_result = @sensory_evaluation.as_json(include: [ :evaluable, :user ])
      json_result[:sensory_evaluation_attachments] = @sensory_evaluation.sensory_evaluation_attachments.map(&:as_json)
      # Convert datetime fields from UTC to team timezone
      json_result[:evaluated_at] = convert_utc_to_team_timezone(json_result[:evaluated_at], @team) if json_result[:evaluated_at]
      json_result[:created_at] = convert_utc_to_team_timezone(json_result[:created_at], @team) if json_result[:created_at]
      json_result[:updated_at] = convert_utc_to_team_timezone(json_result[:updated_at], @team) if json_result[:updated_at]

      render json: json_result
    else
      Rails.logger.error "Failed to update sensory evaluation: #{@sensory_evaluation.errors.full_messages}"
      Rails.logger.info "=== Sensory Evaluation Update Failed ==="
      render json: { errors: @sensory_evaluation.errors }, status: :unprocessable_entity
    end
  end

  def destroy
    @sensory_evaluation.destroy
    head :no_content
  end

  def destroy_attachment
    attachment = @sensory_evaluation.sensory_evaluation_attachments.find(params[:attachment_id])
    attachment.destroy
    head :no_content
  end

  private

  def set_team
    @team = current_user.teams.find(params[:team_id])
  end

  def set_sensory_evaluation
    @sensory_evaluation = @team.sensory_evaluations.find(params[:id])
  end

  def sensory_evaluation_params
    permitted = params.require(:sensory_evaluation).permit(
        :evaluable_type,
        :evaluable_id,
        :evaluated_at,
        :notes,
        :work_order_id,
        images: [],
        evaluations: {},
        sensory_evaluation_attachments_attributes: [
          :id,
          :file_type,
          :caption,
          :version,
          :file,
          :_destroy
        ]
    )

    # Convert evaluated_at from team timezone to UTC if present
    if permitted[:evaluated_at].present?
      converted_time = parse_time_in_team_timezone(permitted[:evaluated_at], @team)
      permitted[:evaluated_at] = converted_time if converted_time
    end

    # Handle polymorphic association
    if permitted[:evaluable_type].present? && permitted[:evaluable_id].present?
      # Validate that the evaluable exists and belongs to the team
      case permitted[:evaluable_type]
      when "WineBatch"
        @team.wine_batches.find(permitted[:evaluable_id])
      when "VineyardBlock"
        @team.vineyard_blocks.find(permitted[:evaluable_id])
      when "Vessel"
        @team.vessels.find(permitted[:evaluable_id])
      else
        raise ActiveRecord::RecordNotFound, "Invalid evaluable_type: #{permitted[:evaluable_type]}"
      end
    else
      # For backward compatibility, try to infer from old parameters
      if params[:sensory_evaluation]&.dig(:wine_batch_id).present?
        permitted[:evaluable_type] = "WineBatch"
        permitted[:evaluable_id] = params[:sensory_evaluation][:wine_batch_id]
      elsif params[:sensory_evaluation]&.dig(:vineyard_block_id).present?
        permitted[:evaluable_type] = "VineyardBlock"
        permitted[:evaluable_id] = params[:sensory_evaluation][:vineyard_block_id]
      elsif params[:sensory_evaluation]&.dig(:vessel_id).present?
        permitted[:evaluable_type] = "Vessel"
        permitted[:evaluable_id] = params[:sensory_evaluation][:vessel_id]
      end
    end

    permitted
  end
end
