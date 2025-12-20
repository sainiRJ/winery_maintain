class BlendingEventsController < ApplicationController
  before_action :set_team
  before_action :set_blending_event,
    only: [ :show, :destroy ]
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :create, :destroy ]

  def index
    @blending_events = @team.blending_events
    @blending_events = apply_sort(@blending_events)
    @blending_events = paginate(@blending_events)

    render :index
  end

  def show
    render :show
  end

  def create
    service = BlendingService.new
    
    # Check raw params to determine format before calling blending_params
    # Handle new payload format with vessels
    if params[:source_vessel_selections].present? || params[:blend_name].present?
      permitted_params = blending_params
      # New format: use vessels with blend amounts
      source_batches = if permitted_params[:source_batch_ids].present?
        @team.wine_batches.find(permitted_params[:source_batch_ids])
      else
        []
      end
      
      source_vessels = []
      source_vessel_blend_amounts = {}
      if permitted_params[:source_vessel_selections].present?
        source_vessel_ids = permitted_params[:source_vessel_selections].map(&:to_i)
        source_vessels = @team.vessels.find(source_vessel_ids)
        
        # If source_batches not provided, derive from vessels
        if source_batches.empty?
          source_batches = source_vessels.map(&:current_wine_batch).compact.uniq
        end
        
        # Parse vessel blend amounts (handle both string and integer keys)
        if permitted_params[:source_vessel_blend_amounts].present?
          permitted_params[:source_vessel_blend_amounts].each do |key, value|
            source_vessel_blend_amounts[key.to_i] = value.to_f
          end
        end
      end
      
      # Get destination vessels
      destination_vessels = []
      if permitted_params[:destination_vessel_selections].present?
        destination_vessel_ids = permitted_params[:destination_vessel_selections].map(&:to_i)
        destination_vessels = @team.vessels.find(destination_vessel_ids)
      end
      
      destination_vessel_blend_amounts = {}
      if permitted_params[:destination_vessel_blend_amounts].present?
        permitted_params[:destination_vessel_blend_amounts].each do |key, value|
          destination_vessel_blend_amounts[key.to_i] = value.to_f
        end
      end
      
      input = BlendingService::Input.new(
        team: @team,
        user: current_user,
        source_batches: source_batches,
        source_vessels: source_vessels,
        source_vessel_blend_amounts: source_vessel_blend_amounts,
        destination_vessels: destination_vessels,
        destination_vessel_blend_amounts: destination_vessel_blend_amounts,
        name: permitted_params[:blend_name],
        vintage: permitted_params[:blend_vintage],
        wine_profile_id: permitted_params[:wine_profile_id],
        state: permitted_params[:blend_state],
        target_volume_liters: permitted_params[:target_volume_liters]&.to_d,
        notes: permitted_params[:notes],
        blended_at: permitted_params[:blend_date_time] ? parse_time_in_team_timezone(permitted_params[:blend_date_time], @team) : nil
      )
    else
      # Old format: use batches directly
      source_batches = @team.wine_batches.find(blending_params[:source_batch_ids])
      destination_vessels = @team.vessels.find(blending_params[:destination_vessel_ids])
      source_volumes = blending_params[:source_volumes].map(&:to_d)
      work_order = if blending_params[:work_order_id]
        @team.work_orders.find(blending_params[:work_order_id])
      end

      input = BlendingService::Input.new(
        team: @team,
        user: current_user,
        source_batches: source_batches,
        source_volumes: source_volumes,
        destination_vessels: destination_vessels,
        name: blending_params[:name],
        notes: blending_params[:notes],
        blended_at: blending_params[:blended_at],
        work_order: work_order
      )
    end

    # Find and delete any draft with the same source batches
    if source_batches.present?
      delete_draft_with_source_batches(source_batches)
    end

    result = service.create_blend(input)
    @blending_event = result.blending_event
    render :show, status: :created
  rescue ArgumentError => e
    Rails.logger.error("Blending error: #{e.message}")
    Rails.logger.error(e.backtrace.join("\n"))
    render json: { errors: [e.message] }, status: :unprocessable_entity
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("Validation error: #{e.record.errors.full_messages.join(', ')}")
    Rails.logger.error(e.backtrace.join("\n"))
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  rescue => e
    Rails.logger.error("Unexpected error: #{e.class.name}: #{e.message}")
    Rails.logger.error(e.backtrace.join("\n"))
    render json: { errors: [e.message] }, status: :unprocessable_entity
  end

  def destroy
    @blending_event.destroy
    head :no_content
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_blending_event
    @blending_event = @team.blending_events.find(params[:id])
  end

  def blending_params
    # Support both old format (nested under :blending_event) and new format (top-level)
    # Prefer top-level params if they have the new format fields, otherwise use nested
    if params[:blend_name].present? || params[:source_vessel_selections].present?
      params_hash = params
    else
      params_hash = params[:blending_event] || params
    end
    
    params_hash.permit(
      # Old format symbols
      :name,
      :notes,
      :blended_at,
      :work_order_id,
      # New format symbols
      :blend_name,
      :blend_vintage,
      :wine_profile_id,
      :blend_date_time,
      :blend_state,
      :target_volume_liters,
      # Hash-style parameters (must come after all symbols)
      source_batch_ids: [],
      source_volumes: [],
      destination_vessel_ids: [],
      source_vessel_selections: [],
      destination_vessel_selections: [],
      source_vessel_blend_amounts: {},
      destination_vessel_blend_amounts: {}
    ).tap do |whitelisted|
      if whitelisted[:source_volumes].present?
        whitelisted[:source_volumes] = whitelisted[:source_volumes].map(&:to_f)
      end
    end
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end

  def delete_draft_with_source_batches(source_batches)
    return if source_batches.blank?

    # Get sorted batch IDs for comparison
    source_batch_ids = source_batches.map(&:id).sort

    # Find draft with matching source batch combination
    draft = @team.blending_drafts.drafts.find do |d|
      draft_batch_ids = d.blending_draft_source_batches.pluck(:wine_batch_id).sort
      draft_batch_ids == source_batch_ids
    end

    # Delete the draft if found (cascades to all related data via dependent: :destroy)
    draft&.destroy
  end
end
