class WorkOrdersController < ApplicationController
  before_action :set_team
  before_action :set_work_order,
    only: [ :show, :update, :destroy, :update_completion_notes, :calculation ]
  before_action :authorize_team_member

  def index
    @work_orders = if params[:wine_batch_id]
      wine_batch = @team.wine_batches.find(params[:wine_batch_id])
      @wine_batch = wine_batch
      main_work_orders = @team.work_orders.where(workable: wine_batch)
      
      # Include source wine batch work orders if source exists
      if wine_batch.source_wine_batch.present?
        source_work_orders = @team.work_orders.where(workable: wine_batch.source_wine_batch)
        main_work_orders = main_work_orders.or(source_work_orders)
      end
      
      main_work_orders
    elsif params[:vineyard_block_id]
      @team.work_orders.where(workable: @team.vineyard_blocks.find(params[:vineyard_block_id]))
    elsif params[:vessel_id]
      @team.work_orders.where(workable: @team.vessels.find(params[:vessel_id]))
    else
      @team.work_orders
    end

    # Add type filtering
    if params[:type].present?
      type_keys = params[:type].is_a?(Array) ? params[:type] : params[:type].to_s.split(",")
      type_classes = type_keys.map { |key| WorkOrder::TYPES[key] }.compact
      @work_orders = @work_orders.where(type: type_classes) if type_classes.any?
    end
    # Filter by status
    if params[:status].present?
      statuses = params[:status].is_a?(Array) ? params[:status] : params[:status].to_s.split(",")
      @work_orders = @work_orders.where(status: statuses)
    end
    # Filter by target date (exact match or date range)
    if params[:target_date].present?
       target_date_values = params[:target_date].is_a?(Array) ? params[:target_date] : params[:target_date].to_s.split(",")

      date_conditions = []
      target_date_values.each do |value|
        case value.strip
        when "due_today"
          date_conditions << @work_orders.where(target_date: Date.current.beginning_of_day..Date.current.end_of_day)

        when "past_due"
          date_conditions << @work_orders.where("target_date < ?", Date.current.beginning_of_day)
        end
      end

      if date_conditions.any?
        @work_orders = date_conditions.reduce(:or)

      end
    elsif params[:start_date].present? && params[:end_date].present?
      @work_orders = @work_orders.where(target_date: params[:start_date]..params[:end_date])
    end

    # Filter by assignee
    if params[:assignee_id].present?
      assignees = params[:assignee_id].is_a?(Array) ? params[:assignee_id] : params[:assignee_id].to_s.split(",")
      @work_orders = @work_orders.where(assignee_id: assignees)
    end
    # Filter by partial title match
    @work_orders = @work_orders.where("title ILIKE ?", "%#{params[:title]}%") if params[:title].present?



    @work_orders = apply_sort(@work_orders)
    @work_orders = paginate(@work_orders)

    render :index
  end

  def show
    render :show
  end

  def create
    @work_order = build_work_order
    @work_order.creator = current_user

    # Params-only volume consistency validation for creation (transfer work orders)
    if (error_msg = validate_transfer_volumes_params(@work_order))
      return render json: { errors: [error_msg] }, status: :unprocessable_entity
    end
    # Params-only structural validation (sources/destinations presence and basic >0 checks)
    if (error_msg = validate_transfer_requirements_params(@work_order))
      return render json: { errors: [error_msg] }, status: :unprocessable_entity
    end

    if @work_order.save
      render :show, status: :created
    else
      Rails.logger.error "Work order validation errors: #{@work_order.errors.full_messages}"
      # Conditionally access work_order_transfer_vessels only if the method exists
      if @work_order.respond_to?(:work_order_transfer_vessels)
        @work_order.work_order_transfer_vessels.each_with_index do |vessel, index|
          Rails.logger.error "Vessel #{index} errors: #{vessel.errors.full_messages}"
        end
      end
      render_validation_errors(@work_order)
    end
  end


  def update
    work_order_attrs = work_order_params
    # Handle additives (deleting old ones, adding new ones, or updating existing ones)
    handle_additives
    # Set completer when marking as completed
    if work_order_attrs[:status] == "completed" && @work_order.status != "completed"
      work_order_attrs[:completer] = current_user
    end

    if @work_order.status != "pending" && work_order_attrs[:status] == "pending"
      work_order_attrs[:status] = @work_order.status
    end

    # Handle transfer event work order specific updates
    if @work_order.is_a?(WorkOrders::TransferWineBatchWorkOrder)
      # Only run transaction if transfer-specific attributes are present
      if work_order_attrs[:status] == "completed"
        begin
          build_transfer_service
          render :show
        rescue => e
          Rails.logger.error "Transfer execution failed: #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
          return render json: { errors: [e.message] }, status: :unprocessable_entity
        end

      elsif work_order_attrs[:work_order_transfer_detail_attributes].present? || 
         work_order_attrs[:work_order_transfer_vessels_attributes].present?
        begin
          ActiveRecord::Base.transaction do
            # Build a new work order with updated attributes to get the structure
            updated_work_order = build_transfer_work_order
            
            # Params-only volume consistency validation before persisting any changes
            if (error_msg = validate_transfer_volumes_params(updated_work_order))
              raise ArgumentError, error_msg
            end
          # Params-only structural validation before persisting any changes
          if (error_msg = validate_transfer_requirements_params(updated_work_order))
            raise ArgumentError, error_msg
          end
            
            # Update basic work order attributes
            if @work_order.update(
              assignee_id: updated_work_order.assignee_id,
              description: updated_work_order.description,
              status: updated_work_order.status
            )
              # Update transfer detail
              if updated_work_order.work_order_transfer_detail.present?
                if @work_order.work_order_transfer_detail.present?
                  @work_order.work_order_transfer_detail.update!(
                    transfer_type: updated_work_order.work_order_transfer_detail.transfer_type,
                    fill_strategy: updated_work_order.work_order_transfer_detail.fill_strategy,
                    total_input_volume_liters: updated_work_order.work_order_transfer_detail.total_input_volume_liters,
                    total_output_volume_liters: updated_work_order.work_order_transfer_detail.total_output_volume_liters,
                    volume_loss: updated_work_order.work_order_transfer_detail.volume_loss,
                    notes: updated_work_order.work_order_transfer_detail.notes
                  )
                else
                  @work_order.create_work_order_transfer_detail!(
                    transfer_type: updated_work_order.work_order_transfer_detail.transfer_type,
                    fill_strategy: updated_work_order.work_order_transfer_detail.fill_strategy,
                    total_input_volume_liters: updated_work_order.work_order_transfer_detail.total_input_volume_liters,
                    total_output_volume_liters: updated_work_order.work_order_transfer_detail.total_output_volume_liters,
                    volume_loss: updated_work_order.work_order_transfer_detail.volume_loss,
                    notes: updated_work_order.work_order_transfer_detail.notes
                  )
                end
              end

              # Update transfer vessels
              if updated_work_order.work_order_transfer_vessels.any?
                # Clear existing vessels
                @work_order.work_order_transfer_vessels.destroy_all
                
                # Create new vessels from the built work order
                updated_work_order.work_order_transfer_vessels.each do |vessel|
                  @work_order.work_order_transfer_vessels.create!(
                    vessel_id: vessel.vessel_id,
                    wine_batch_id: vessel.wine_batch_id,
                    role: vessel.role,
                    volume_liters: vessel.volume_liters,
                    is_completed: vessel.is_completed,
                    final_utilization: vessel.final_utilization
                  )
                end

                # Update wine batch associations
                wine_batch_ids = updated_work_order.work_order_wine_batches.map(&:wine_batch_id).compact.uniq

                # Clear existing wine batch associations
                @work_order.work_order_wine_batches.destroy_all
                
                # Create new wine batch associations
                wine_batch_ids.each do |wine_batch_id|
                  @work_order.work_order_wine_batches.create!(wine_batch_id: wine_batch_id)
                end
              end

              render :show
            else
              render_validation_errors(@work_order)
            end
          end
        rescue ArgumentError => e
          Rails.logger.error "Transfer work order validation failed: #{e.message}"
          return render json: { errors: [e.message] }, status: :unprocessable_entity
        rescue => e
          Rails.logger.error "Transfer work order update failed: #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
          return render json: { errors: [e.message] }, status: :unprocessable_entity
        end
      else
        # Simple update for status-only changes
        if @work_order.update(work_order_attrs)
          render :show
        else
          render_validation_errors(@work_order)
        end
      end
    else
      # Handle non-transfer work orders
      if @work_order.update(work_order_attrs)
        render :show
      else
        render_validation_errors(@work_order)
      end
    end
  end

  def destroy
    @work_order.destroy
    head :no_content
  end

  def save_as_draft
    @work_order = @team.work_orders.find(params[:id])
    
    unless @work_order.is_a?(WorkOrders::TransferWineBatchWorkOrder)
      return render json: { error: "Work order is not a transfer work order" }, status: :bad_request
    end
    
    if params[:notes].present?
      @work_order.work_order_transfer_detail.update!(notes: params[:notes])
    end
    
    if params[:vessel_completions].present?
      params[:vessel_completions].each do |vessel_id, is_completed|
        vessel = @work_order.work_order_transfer_vessels.find_by(vessel_id: vessel_id)
        vessel&.update!(is_completed: is_completed == 'true' || is_completed == true)
      end
    end
    
    render json: {
      
      work_order: {
        id: @work_order.id,
        status: @work_order.status,
        notes: @work_order.work_order_transfer_detail&.notes,
        updated_at: @work_order.updated_at
      }
    }
  end
   def calculation
    unless @work_order.is_a?(WorkOrders::TransferWineBatchWorkOrder)
      return render json: { error: "Work order is not a transfer work order" }, status: :bad_request
    end

    # Parse request parameters
    calculation_params = params.require(:calculation).permit(
      :source_wine_batch_id,
      :transfer_type,
      source_vessels: [:id, :transfer_volume],
      destination_vessel_ids: []
    )

    source_wine_batch_id = calculation_params[:source_wine_batch_id]&.to_i
    source_vessels_data = calculation_params[:source_vessels] || []
    destination_vessel_ids = calculation_params[:destination_vessel_ids] || []
    transfer_type = calculation_params[:transfer_type] || @work_order.work_order_transfer_detail&.transfer_type || 'direct'

    # Validate required parameters
    errors = []
    errors << "source_wine_batch_id is required" if source_wine_batch_id.blank?
    errors << "source_vessels must be an array with at least one vessel" if source_vessels_data.empty?
    errors << "destination_vessel_ids must be an array with at least one vessel" if destination_vessel_ids.empty?
    errors << "Invalid transfer_type. Must be one of: direct, topping_off, rack_and_return" unless %w[direct topping_off rack_and_return].include?(transfer_type)

    if errors.any?
      return render json: { errors: errors }, status: :bad_request
    end

    begin
      # Fetch source wine batch
      source_wine_batch = @team.wine_batches.find(source_wine_batch_id)

      # Validate and fetch source vessels
      source_vessel_ids = source_vessels_data.map { |sv| sv[:id].to_i }
      source_vessels = @team.vessels.where(id: source_vessel_ids).order(:id)
      
      if source_vessels.count != source_vessel_ids.length
        found_ids = source_vessels.pluck(:id)
        missing_ids = source_vessel_ids - found_ids
        return render json: { 
          error: "Some source vessels not found or don't belong to team. Missing IDs: #{missing_ids.join(', ')}" 
        }, status: :bad_request
      end

      # Validate source vessels and calculate total transfer volume
      total_transfer_volume = 0.0
      source_vessel_errors = []

      source_vessels.each do |vessel|
        vessel_data = source_vessels_data.find { |sv| sv[:id].to_i == vessel.id }
        transfer_volume = vessel_data[:transfer_volume]&.to_f || 0

        if transfer_volume <= 0
          source_vessel_errors << "Transfer volume must be greater than 0 for vessel #{vessel.name} (ID: #{vessel.id})"
          next
        end


        available_volume = vessel.utilized_quantity_liters || 0
        if transfer_volume > available_volume
          source_vessel_errors << "Transfer volume (#{transfer_volume}L) exceeds available volume (#{available_volume}L) in vessel #{vessel.name} (ID: #{vessel.id})"
          next
        end

        total_transfer_volume += transfer_volume
      end

      if source_vessel_errors.any?
        return render json: { errors: source_vessel_errors }, status: :bad_request
      end

      # Fetch and validate destination vessels
      destination_vessels = @team.vessels.where(id: destination_vessel_ids).order(:id)
      
      if destination_vessels.count != destination_vessel_ids.length
        found_ids = destination_vessels.pluck(:id)
        missing_ids = destination_vessel_ids.map(&:to_i) - found_ids
        return render json: { 
          error: "Some destination vessels not found or don't belong to team. Missing IDs: #{missing_ids.join(', ')}" 
        }, status: :bad_request
      end

      # Validate destination vessels based on transfer type

      # Calculate distribution based on transfer type
      distribution_result = calculate_transfer_distribution(
        transfer_type: transfer_type,
        total_transfer_volume: total_transfer_volume,
        destination_vessels: destination_vessels,
        source_vessels: source_vessels,
        source_vessels_data: source_vessels_data
      )

      # Build response
      render json: {
        calculation: {
          transfer_type: transfer_type,
          source_wine_batch: {
            id: source_wine_batch.id,
            name: source_wine_batch.name
          },
          source_vessels: source_vessels.map do |vessel|
            vessel_data = source_vessels_data.find { |sv| sv[:id].to_i == vessel.id }
            transfer_volume = vessel_data[:transfer_volume]&.to_f || 0
            {
              id: vessel.id,
              name: vessel.name,
              capacity_liters: vessel.capacity_liters,
              current_utilization_liters: vessel.utilized_quantity_liters || 0,
              transfer_volume_liters: transfer_volume,
              remaining_volume_liters: (vessel.utilized_quantity_liters || 0) - transfer_volume
            }
          end,
          temporary_vessels: distribution_result[:temporary_distribution],
          destination_distribution: distribution_result[:distribution],
          totals: distribution_result[:totals]
        }
      }

    rescue ActiveRecord::RecordNotFound => e
      render json: { error: "Record not found: #{e.message}" }, status: :not_found
    rescue => e
      Rails.logger.error "Calculation error: #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
      render json: { error: "Calculation failed: #{e.message}" }, status: :unprocessable_entity
    end
  end

  def update_completion_notes
    ActiveRecord::Base.transaction do
      completion_notes_params = params.require(:completion_notes).permit(
        :notes, :status,
        attachments: [ :id, :action, :file_type, :caption, :file ]
      )

      @work_order.assign_attributes(
        completion_notes: completion_notes_params[:notes],
        completion_notes_status: completion_notes_params[:status] || "draft",
        completion_notes_expires_at: 30.days.from_now
      )

      if completion_notes_params[:attachments].present?
        duplicate_check_result = handle_attachments(completion_notes_params[:attachments])
        if duplicate_check_result
          return render json: duplicate_check_result.except(:status), status: duplicate_check_result[:status]
        end
      end

      if completion_notes_params[:status] == "submitted"
        @work_order.assign_attributes(
          status: "completed",
          completion_date: Time.current,
          completer: current_user
        )
      end

      @work_order.save!
    end

    render json: {
      work_order: {
        id: @work_order.id,
        completion_notes: @work_order.completion_notes,
        completion_notes_status: @work_order.completion_notes_status,
        completion_notes_expires_at: convert_utc_to_team_timezone(@work_order.completion_notes_expires_at, @team),
        status: @work_order.status,
        completion_date: convert_utc_to_team_timezone(@work_order.completion_date, @team)
      },
      attachments: @work_order.work_order_attachments.map do |attachment|
        {
          id: attachment.id,
          file_type: attachment.file_type,
          caption: attachment.caption,
          version: attachment.version,
          file_url: attachment.file_url,
          thumbnail_url: attachment.thumbnail_url,
          expires_at: attachment.url_expires_at,
          original_filename: attachment.original_filename,
          file_size: attachment.file_size,
          content_type: attachment.content_type
        }
      rescue => e
        Rails.logger.error "Error serializing attachment #{attachment.id}: #{e.message}"
        {
          id: attachment.id,
          file_type: attachment.file_type,
          caption: attachment.caption,
          version: attachment.version,
          file_url: nil,
          thumbnail_url: nil,
          expires_at: nil,
          original_filename: attachment.original_filename,
          file_size: attachment.file_size,
          content_type: attachment.content_type,
          error: "Failed to generate URLs"
        }
      end,
      saved_at: Time.current
    }
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error "Validation error: #{e.record.errors.full_messages}"
    render json: {
      errors: e.record.errors.full_messages,
      work_order_status: @work_order.status,
      completion_notes_status: @work_order.completion_notes_status
    }, status: :unprocessable_entity
  rescue => e
    Rails.logger.error "Unexpected error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")
    render json: { error: "Failed to save completion notes", details: e.message }, status: :unprocessable_entity
  end


  def sensory_evaluations
    unless params[:wine_batch_id].present? || params[:vineyard_block_id].present?
      return render json: { error: "Either wine_batch_id or vineyard_block_id must be provided" }, status: :bad_request
    end

    if params[:wine_batch_id].present? && params[:vineyard_block_id].present?
      return render json: { error: "Provide only one of wine_batch_id or vineyard_block_id" }, status: :bad_request
    end

    workable = if params[:wine_batch_id].present?
      @team.wine_batches.find(params[:wine_batch_id])
    else
      @team.vineyard_blocks.find(params[:vineyard_block_id])
    end

    @sensory_evaluations = @team.work_orders
      .where(workable: workable, type: "WorkOrders::SensoryEvaluationWorkOrder")
      .includes(:creator, :completer, :assignee, :work_order_attachments)
      .order(created_at: :desc)

    @sensory_evaluations = paginate(@sensory_evaluations)

    # Render the response
    render json: {
      workable_type: workable.class.name,
      workable_id: workable.id,
      workable_name: workable.respond_to?(:name) ? workable.name : workable.id,
      sensory_evaluations: @sensory_evaluations.items.map do |work_order|
        {
          id: work_order.id,
          title: work_order.title,
          description: work_order.description,
          status: work_order.status,
          target_date: convert_utc_to_team_timezone(work_order.target_date, @team),
          completion_date: convert_utc_to_team_timezone(work_order.completion_date, @team),
          created_at: convert_utc_to_team_timezone(work_order.created_at, @team),
          updated_at: convert_utc_to_team_timezone(work_order.updated_at, @team),
          creator: work_order.creator ? {
            id: work_order.creator.id,
            name: work_order.creator.name,
            email: work_order.creator.email
          } : nil,
          completer: work_order.completer ? {
            id: work_order.completer.id,
            name: work_order.completer.name,
            email: work_order.completer.email
          } : nil,
          assignee: work_order.assignee ? {
            id: work_order.assignee.id,
            name: work_order.assignee.name,
            email: work_order.assignee.email
          } : nil,
          sensory_details: {
            taste: work_order.details["taste"],
            smell: work_order.details["smell"],
            appearance: work_order.details["appearance"],
            touch: work_order.details["touch"]
          },
          attachments: work_order.work_order_attachments.map do |attachment|
            begin
              {
                id: attachment.id,
                file_type: attachment.file_type,
                caption: attachment.caption,
                version: attachment.version,
                file_url: attachment.file_url,
                thumbnail_url: attachment.thumbnail_url,
                expires_at: attachment.url_expires_at,
                original_filename: attachment.original_filename,
                file_size: attachment.file_size,
                content_type: attachment.content_type
              }
            rescue => e
              Rails.logger.error "Error serializing attachment #{attachment.id}: #{e.message}"
              {
                id: attachment.id,
                file_type: attachment.file_type,
                caption: attachment.caption,
                version: attachment.version,
                file_url: nil,
                thumbnail_url: nil,
                expires_at: nil,
                original_filename: attachment.original_filename,
                file_size: attachment.file_size,
                content_type: attachment.content_type,
                error: "Failed to generate URLs: #{e.message}"
              }
            end
          end
        }
      end,
      pagination: {
        total_count: @sensory_evaluations.total_count,
        total_pages: @sensory_evaluations.total_pages,
        current_page: @sensory_evaluations.current_page,
        per_page: @sensory_evaluations.per_page
      }
    }
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_work_order
    @work_order = @team.work_orders.find(params[:id])
  end

  def build_work_order
    type_key = work_order_params[:type]
    raise ArgumentError, "Work order type required" unless type_key.present?

    type_class = WorkOrder::TYPES[type_key]
    raise ArgumentError, "Invalid work order type: #{type_key}" unless type_class.present?

    case type_class
    when WorkOrders::TransferWineBatchWorkOrder.name
      build_transfer_work_order

    when WorkOrders::BottleWineBatchWorkOrder.name
    when WorkOrders::TransferWineBatchWorkOrder.name
      build_transfer_work_order

    when WorkOrders::BottleWineBatchWorkOrder.name
      # Only WineBatch allowed
      raise ArgumentError, "wine_batch_id is required for this work order type" unless work_order_params[:wine_batch_id].present?

      wine_batch = @team.wine_batches.find(work_order_params[:wine_batch_id])
      @team.work_orders.build(
        work_order_params.merge(
          type: type_class,
          workable: wine_batch,
        )
      )

    when WorkOrders::MeasurementWorkOrder.name
      # Allow either WineBatch, VineyardBlock, or Vessel (but not multiple)
      provided_ids = [
        work_order_params[:wine_batch_id].present?,
        work_order_params[:vineyard_block_id].present?,
        work_order_params[:vessel_id].present?
      ].count(true)

      if provided_ids > 1
        raise ArgumentError, "Provide only one of wine_batch_id, vineyard_block_id, or vessel_id"
      elsif provided_ids == 0
        raise ArgumentError, "Either wine_batch_id, vineyard_block_id, or vessel_id must be provided"
      end

      workable =
        if work_order_params[:wine_batch_id].present?
          @team.wine_batches.find(work_order_params[:wine_batch_id])
        elsif work_order_params[:vineyard_block_id].present?
          @team.vineyard_blocks.find(work_order_params[:vineyard_block_id])
        elsif work_order_params[:vessel_id].present?
          @team.vessels.find(work_order_params[:vessel_id])
        end

      @team.work_orders.build(
        work_order_params.merge(
          type: type_class,
          workable: workable
        )
      )


    when WorkOrders::AdditiveWorkOrder.name
      wine_batch = @team.wine_batches.find(work_order_params[:wine_batch_id])
      clean_params = work_order_params.except(:wine_batch_id)
      @team.work_orders.build(
        clean_params.merge(
          type: type_class,
          workable: wine_batch
        )
      )

    when WorkOrders::VineyardBlockWorkOrder.name
      vineyard_block = @team.vineyard_blocks.find(work_order_params[:vineyard_block_id])
      @team.work_orders.build(
        work_order_params.merge(
          type: type_class,
          workable: vineyard_block,
        )
      )

    when WorkOrders::VesselMaintenanceWorkOrder.name
      vessel = @team.vessels.find(work_order_params[:vessel_id])
      @team.work_orders.build(
        work_order_params.merge(
          type: type_class,
          workable: vessel,
        )
      )

    when WorkOrders::GenericWorkOrder.name
      # For generic work orders, we need to handle the workable association properly
      work_order = @team.work_orders.build(work_order_params.merge(type: type_class))

      if work_order_params[:wine_batch_id].present?
        work_order.workable = @team.wine_batches.find(work_order_params[:wine_batch_id])
      elsif work_order_params[:vineyard_block_id].present?
        work_order.workable = @team.vineyard_blocks.find(work_order_params[:vineyard_block_id])
      elsif work_order_params[:vessel_id].present?
        work_order.workable = @team.vessels.find(work_order_params[:vessel_id])
      end

      work_order

    when WorkOrders::SensoryEvaluationWorkOrder.name
      # Allow either WineBatch, VineyardBlock, or Vessel (but not multiple)
      provided_ids = [
        work_order_params[:wine_batch_id].present?,
        work_order_params[:vineyard_block_id].present?,
        work_order_params[:vessel_id].present?
      ].count(true)

      if provided_ids > 1
        raise ArgumentError, "Provide only one of wine_batch_id, vineyard_block_id, or vessel_id"
      elsif provided_ids == 0
        raise ArgumentError, "Either wine_batch_id, vineyard_block_id, or vessel_id must be provided"
      end

      workable =
        if work_order_params[:wine_batch_id].present?
          @team.wine_batches.find(work_order_params[:wine_batch_id])
        elsif work_order_params[:vineyard_block_id].present?
          @team.vineyard_blocks.find(work_order_params[:vineyard_block_id])
        elsif work_order_params[:vessel_id].present?
          @team.vessels.find(work_order_params[:vessel_id])
        end

      @team.work_orders.build(
        work_order_params.merge(
          type: type_class,
          workable: workable
        )
      )
    end
  end

  def work_order_params
    params.require(:work_order).permit(
      :type,
      :title,
      :description,
      :completion_date,
      :target_date,
      :status,
      :wine_batch_id,
      :vineyard_block_id,
      :vessel_id,
      :assignee_id,
      :future_state,
      :future_state,
      required_measurements: [],
      source_batch_ids: [],
      additives_attributes: [ :id, :additive_type, :additive_unit, :additive_amount, :status, :_destroy ],
      sensory_evaluations_attributes: [
        :id,
        :evaluated_at,
        :notes,
        :_destroy,
        evaluations: {},
        sensory_evaluation_attachments_attributes: [
          :id,
          :file_type,
          :caption,
          :version,
          :file,
          :_destroy
        ]
      ],
      work_order_transfer_detail_attributes: [
        :id, :transfer_type, :fill_strategy, :total_input_volume_liters, 
        :total_output_volume_liters, :notes, :volume_loss
      ],
      work_order_transfer_vessels_attributes: [
        :id, :vessel_id, :wine_batch_id, :role, :volume_liters, :final_utilization
      ]
    ).tap do |whitelisted|
      # Set default status if not provided
      whitelisted[:status] ||= "pending"

      # Convert target_date from team timezone to UTC if present
      if whitelisted[:target_date].present?
        converted_time = parse_time_in_team_timezone(whitelisted[:target_date], @team)
        whitelisted[:target_date] = converted_time if converted_time
      end

      # Convert completion_date from team timezone to UTC if present
      if whitelisted[:completion_date].present?
        converted_time = parse_time_in_team_timezone(whitelisted[:completion_date], @team)
        whitelisted[:completion_date] = converted_time if converted_time
      end

      # Pass required_measurements to details
      if whitelisted[:required_measurements].present?
        required_measurements = whitelisted.delete(:required_measurements)
        whitelisted[:details] = { required_measurements: }
      end

      # Set default values for sensory evaluations
      if whitelisted[:sensory_evaluations_attributes].present?
        # sensory_evaluations_attributes is a hash with numeric keys, not an array
        whitelisted[:sensory_evaluations_attributes].each_value do |sensory_attrs|
          # Convert evaluated_at from team timezone to UTC if present, otherwise use current time
          if sensory_attrs[:evaluated_at].present?
            converted_time = parse_time_in_team_timezone(sensory_attrs[:evaluated_at], @team)
            sensory_attrs[:evaluated_at] = converted_time if converted_time
          else
            sensory_attrs[:evaluated_at] = Time.current
          end
          sensory_attrs[:team_id] = @team.id
          sensory_attrs[:user_id] = current_user.id
          # Don't set work_order_id here - it will be set after save via association

          # Set evaluable from work order's workable (workable is set in build_work_order)
          if @work_order&.workable.present?
            sensory_attrs[:evaluable_type] = @work_order.workable.class.name
            sensory_attrs[:evaluable_id] = @work_order.workable.id
          else
            # Fallback: Try to get evaluable from params if workable not set yet
            work_order_params_raw = params.dig(:work_order) || {}
            if work_order_params_raw[:wine_batch_id].present?
              sensory_attrs[:evaluable_type] = "WineBatch"
              sensory_attrs[:evaluable_id] = work_order_params_raw[:wine_batch_id]
            elsif work_order_params_raw[:vineyard_block_id].present?
              sensory_attrs[:evaluable_type] = "VineyardBlock"
              sensory_attrs[:evaluable_id] = work_order_params_raw[:vineyard_block_id]
            elsif work_order_params_raw[:vessel_id].present?
              sensory_attrs[:evaluable_type] = "Vessel"
              sensory_attrs[:evaluable_id] = work_order_params_raw[:vessel_id]
            end
          end
        end
      end

      if whitelisted[:work_order_transfer_vessels_attributes].present?
        whitelisted[:work_order_transfer_vessels_attributes].each do |vessel_attrs|
          if vessel_attrs[:role] == "source"
            vessel_attrs.delete(:final_utilization)
          elsif vessel_attrs[:role] == "destination"
            # Ensure final_utilization is present for destination vessels
            if vessel_attrs[:final_utilization].blank?
              raise ArgumentError, "final_utilization is required for destination vessels"
            end
          elsif vessel_attrs[:role] == "temporary"
            # Temporary vessels don't need final_utilization
            vessel_attrs.delete(:final_utilization)
          end
        end
      end
    end
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end
   def handle_attachments(attachments_params)
    attachments_params.each do |attachment_data|
      case attachment_data[:action]
      when "create"
        if attachment_data[:file].present?
          duplicate_error = check_for_duplicate_attachment(attachment_data[:file])
          if duplicate_error
            return {
              message: duplicate_error,
              errors: [ duplicate_error ],
              status: :unprocessable_entity
            }
          end
        end

        attachment = @work_order.work_order_attachments.build(
          file_type: attachment_data[:file_type],
          caption: attachment_data[:caption],
          version: 1
        )

        if attachment_data[:file].present?


          if attachment_data[:file].is_a?(String)
            if attachment_data[:file].start_with?("data:")
              content_type = attachment_data[:file].match(/data:(.*?);/)[1]
              file_data = Base64.decode64(attachment_data[:file].split(",")[1])
            else
              content_type = "image/png"
              file_data = Base64.decode64(attachment_data[:file])
            end
            extension = case content_type
            when "image/jpeg", "image/jpg" then ".jpg"
            when "image/png" then ".png"
            when "image/heic" then ".heic"
            when "application/pdf" then ".pdf"
            when "application/msword" then ".doc"
            when "application/vnd.openxmlformats-officedocument.wordprocessingml.document" then ".docx"
            when "application/vnd.ms-excel" then ".xls"
            when "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" then ".xlsx"
            when "text/plain" then ".txt"
            when "text/csv" then ".csv"
            else ".bin"
            end

            filename = "work_order_#{@work_order.id}_attachment_#{Time.current.to_i}#{extension}"

            # Attach the file first
            attachment.file.attach(
              io: StringIO.new(file_data),
              filename: filename,
              content_type: content_type
            )

            # Verify the file was attached before saving
            unless attachment.file.attached?
              Rails.logger.error "Failed to attach file for attachment #{attachment.id}"
              next
            end

          else

            # For file objects, attach directly
            attachment.file.attach(attachment_data[:file])

            # Verify the file was attached before saving
            unless attachment.file.attached?
              Rails.logger.error "Failed to attach file object for attachment #{attachment.id}"
              next
            end

          end
        else
          Rails.logger.info "No file data provided for attachment"
        end

        # Only save if file was successfully attached or if no file was required
        if attachment.file.attached? || attachment_data[:file].blank?
          attachment.save!
        else
          Rails.logger.error "Skipping attachment save - file not attached"
        end

      when "update"
        attachment = @work_order.work_order_attachments.find_by(id: attachment_data[:id])
        if attachment
          attachment.update!(
            caption: attachment_data[:caption]
          )
        else
          Rails.logger.warn "Attachment with id #{attachment_data[:id]} not found for update"
        end

      when "replace"
        attachment = @work_order.work_order_attachments.find_by(id: attachment_data[:id])
        if attachment
          attachment.update!(
            version: attachment.version + 1
          )

          if attachment_data[:file].present?
            attachment.file.attach(attachment_data[:file])
          end

          attachment.save!
        else
          Rails.logger.warn "Attachment with id #{attachment_data[:id]} not found for replace"
        end

      when "delete"
        attachment = @work_order.work_order_attachments.find_by(id: attachment_data[:id])
        if attachment
          attachment.destroy!
        else
          Rails.logger.warn "Attachment with id #{attachment_data[:id]} not found for deletion"
        end
      end
    end

    nil
  end

  private

  def check_for_duplicate_attachment(file_data)
    existing_attachments = @work_order.work_order_attachments.includes(:file_attachment)

    existing_attachments.each do |existing_attachment|
      next unless existing_attachment.file.attached?

      current_hash = calculate_file_hash(file_data)
      existing_hash = calculate_file_hash(existing_attachment.file)

      if current_hash == existing_hash
        return "This file appears to be a duplicate of an existing attachment"
      end
    end

    nil
  end

  def calculate_transfer_distribution(transfer_type:, total_transfer_volume:, destination_vessels:, source_vessels: nil, source_vessels_data: nil)
    case transfer_type
    when 'direct'
      calculate_direct_sequential_distribution(
        total_transfer_volume: total_transfer_volume,
        destination_vessels: destination_vessels
      )
    when 'topping_off'
      calculate_topping_off_sequential_distribution(
        total_transfer_volume: total_transfer_volume,
        destination_vessels: destination_vessels
      )
    when 'rack_and_return'
      calculate_rack_and_return_distribution(
        total_transfer_volume: total_transfer_volume,
        source_vessels: source_vessels || [],
        source_vessels_data: source_vessels_data || [],
        temporary_vessels: destination_vessels
      )
    else
      raise ArgumentError, "Unsupported transfer type: #{transfer_type}"
    end
  end

  # Validates transfer volumes using only the in-memory params-built work_order
  # Returns an error message string if invalid, otherwise nil
  def validate_transfer_volumes_params(work_order)
    return nil unless work_order.is_a?(WorkOrders::TransferWineBatchWorkOrder)
    detail = work_order.work_order_transfer_detail
    return nil unless detail.present?

    sources = work_order.work_order_transfer_vessels.select { |v| v.role == 'source' }
    dests   = work_order.work_order_transfer_vessels.select { |v| v.role == 'destination' }

    total_in  = sources.sum { |v| v.volume_liters.to_f }
    total_out = dests.sum   { |v| v.volume_liters.to_f }

    if total_in > 0 && (detail.total_input_volume_liters.to_f - total_in).abs > 0.01
      return "Total input volume (#{detail.total_input_volume_liters}) doesn't match source vessels total (#{total_in})"
    end
    if total_out > 0 && (detail.total_output_volume_liters.to_f - total_out).abs > 0.01
      return "Total output volume (#{detail.total_output_volume_liters}) doesn't match destination vessels total (#{total_out})"
    end

    nil
  end

  # Validates source/destination presence and basic positive volumes using params-built work_order
  # Returns an error message string if invalid, otherwise nil
  def validate_transfer_requirements_params(work_order)
    return nil unless work_order.is_a?(WorkOrders::TransferWineBatchWorkOrder)

    source_items = work_order.work_order_transfer_vessels.select { |v| v.role == 'source' }
    dest_items   = work_order.work_order_transfer_vessels.select { |v| v.role == 'destination' }
    temp_items   = work_order.work_order_transfer_vessels.select { |v| v.role == 'temporary' }
    transfer_type = work_order.work_order_transfer_detail&.transfer_type

    return "Work order transfer vessels At least one source vessel is required" if source_items.empty?
    return "Work order transfer vessels At least one destination vessel is required" if dest_items.empty?

    if source_items.any? && source_items.all? { |v| v.volume_liters.to_f <= 0 }
      return "Work order transfer vessels At least one source vessel must have volume greater than 0"
    end
    if dest_items.any? && dest_items.all? { |v| v.volume_liters.to_f <= 0 }
      return "Work order transfer vessels At least one destination vessel must have volume greater than 0"
    end

    # Temporary vessels validation (for rack_and_return transfers)
    if transfer_type == 'rack_and_return'
      return "Work order transfer vessels At least one temporary vessel is required" if temp_items.empty?
      if temp_items.any? { |v| v.volume_liters.to_f <= 0 }
        return "Work order transfer vessels Temporary vessel transfer volume must be greater than 0"
      end
    end

    nil
  end

  def calculate_direct_sequential_distribution(total_transfer_volume:, destination_vessels:)
    distribution = []
    remaining_volume = total_transfer_volume

    destination_vessels.each do |vessel|
      break if remaining_volume <= 0.01 # Allow small floating point differences

      # Calculate available capacity (full capacity since vessel is empty for direct transfer)
      available_capacity = vessel.capacity_liters
      
      # Calculate volume to assign to this vessel (sequential fill: fill to capacity or remaining volume)
      volume_for_vessel = [remaining_volume, available_capacity].min
      
      # Calculate final utilization (same as volume since vessel starts empty)
      final_utilization = volume_for_vessel

      distribution << {
        vessel_id: vessel.id,
        vessel_name: vessel.name,
        capacity_liters: vessel.capacity_liters,
        current_utilization_liters: 0,
        volume_liters: volume_for_vessel,
        final_utilization_liters: final_utilization,
        is_full: volume_for_vessel >= available_capacity
      }

      remaining_volume -= volume_for_vessel
    end

    total_distributed = distribution.sum { |d| d[:volume_liters] }
    total_capacity = distribution.sum { |d| d[:capacity_liters].to_f }
    utilization_percentage = total_capacity.positive? ? ((total_distributed / total_capacity) * 100.0) : 0.0

    {
      distribution: distribution,
      totals: {
        transfer_volume_liters: total_transfer_volume,
        total_distributed_liters: total_distributed,
        remaining_volume_liters: total_transfer_volume - total_distributed,
        fully_distributed: (total_transfer_volume - total_distributed) <= 0.01,
        utilization_percentage: utilization_percentage
      }
    }
  end

  def calculate_topping_off_sequential_distribution(total_transfer_volume:, destination_vessels:)
    distribution = []
    
    # Calculate even distribution: total volume divided by number of destination vessels
    number_of_vessels = destination_vessels.count
    volume_per_vessel = total_transfer_volume / number_of_vessels

    destination_vessels.each do |vessel|
      current_utilization = vessel.utilized_quantity_liters || 0

      volume_for_vessel = volume_per_vessel

      if volume_per_vessel > vessel.capacity_liters
        volume_for_vessel = vessel.capacity_liters
      end
      
      # Each vessel gets the same amount (even distribution)
      
      # Final utilization stays the same as current (saved in final_utilization column during creation)
      # This is what gets saved to work_order_transfer_vessels.final_utilization
      final_utilization = current_utilization

      distribution << {
        vessel_id: vessel.id,
        vessel_name: vessel.name,
        capacity_liters: vessel.capacity_liters,
        current_utilization_liters: current_utilization,
        volume_liters: volume_for_vessel,
        final_utilization_liters: final_utilization,
        is_full: current_utilization >= vessel.capacity_liters
      }
    end

    total_distributed = distribution.sum { |d| d[:volume_liters] }
    total_capacity = distribution.sum { |d| d[:capacity_liters].to_f }
    utilization_percentage = total_capacity.positive? ? ((total_distributed / total_capacity) * 100.0) : 0.0

    {
      distribution: distribution,
      totals: {
        transfer_volume_liters: total_transfer_volume,
        total_distributed_liters: total_distributed,
        remaining_volume_liters: 0, # Even distribution should use all volume
        fully_distributed: true,
        utilization_percentage: utilization_percentage
      }
    }
  end

  def calculate_rack_and_return_distribution(total_transfer_volume:, source_vessels:, source_vessels_data:, temporary_vessels:)
    # Map of how much each source gives out
    desired_refill_by_source_id = {}
    source_vessels.each do |sv|
      data = source_vessels_data.find { |d| d[:id].to_i == sv.id } || {}
      desired_refill_by_source_id[sv.id] = (data[:transfer_volume] || data["transfer_volume"]) .to_f
    end

    # 1) Fill temporary vessels sequentially with total volume
    temp_distribution = []
    remaining = total_transfer_volume
    temporary_vessels.each do |tv|
      break if remaining <= 0.01
      capacity = tv.capacity_liters
      assign = [remaining, capacity].min
      temp_distribution << {
        vessel_id: tv.id,
        vessel_name: tv.name,
        capacity_liters: tv.capacity_liters,
        current_utilization_liters: 0,
        volume_liters: assign,
        final_utilization_liters: assign,
        is_full: assign >= capacity
      }
      remaining -= assign
    end


    # 2) Refill source vessels with exactly what they gave, pulling from temp pool sequentially
    pool = temp_distribution.map { |d| { id: d[:vessel_id], remaining: d[:volume_liters] } }
    destination_distribution = []

    source_vessels.each do |sv|
      current_util = sv.utilized_quantity_liters || 0
      capacity = sv.capacity_liters
      give_out = desired_refill_by_source_id[sv.id] || 0.0
      to_fill_back = give_out

      filled = 0.0
      pool.each do |p|
        break if filled >= to_fill_back
        can_take = [p[:remaining], to_fill_back - filled].min
        next if can_take <= 0
        p[:remaining] -= can_take
        filled += can_take
      end

      final_util = current_util - give_out + filled

      destination_distribution << {
        vessel_id: sv.id,
        vessel_name: sv.name,
        capacity_liters: capacity,
        current_utilization_liters: current_util,
        volume_liters: filled,
        final_utilization_liters: final_util,
        is_full: final_util >= capacity
      }
    end

    total_temp_assigned = temp_distribution.sum { |d| d[:volume_liters] }
    total_refilled = destination_distribution.sum { |d| d[:volume_liters] }
    remaining_in_pool = pool.sum { |p| p[:remaining] }
    total_destination_capacity = destination_distribution.sum { |d| d[:capacity_liters].to_f }
    utilization_percentage = total_destination_capacity.positive? ? ((total_refilled / total_destination_capacity) * 100.0) : 0.0

    {
      temporary_distribution: temp_distribution,
      distribution: destination_distribution,
      totals: {
        transfer_volume_liters: total_transfer_volume,
        temporary_assigned_liters: total_temp_assigned,
        total_distributed_liters: total_refilled,
        remaining_temporary_liters: remaining_in_pool,
        fully_distributed: remaining_in_pool <= 0.01,
        utilization_percentage: utilization_percentage
      }
    }
  end

  def calculate_file_hash(file_input)
    require "digest"

    chunk_size = 8 * 1024
    digest = Digest::SHA256.new

    if file_input.respond_to?(:open) && file_input.respond_to?(:byte_size)
      file_input.open do |file|
        chunk = file.read(chunk_size)
        digest.update(chunk) if chunk
      end
    elsif file_input.is_a?(String)
      if file_input.start_with?("data:")
        content_type = file_input.match(/data:(.*?);/)[1]
        file_data = Base64.decode64(file_input.split(",")[1])
      else
        file_data = Base64.decode64(file_input)
      end

      chunk = file_data.bytesize > chunk_size ? file_data[0, chunk_size] : file_data
      digest.update(chunk)
    elsif file_input.respond_to?(:read) && file_input.respond_to?(:rewind)
      # For file objects
      chunk = file_input.read(chunk_size)
      digest.update(chunk) if chunk
      file_input.rewind
    else
      return nil
    end

    digest.hexdigest
  rescue => e
    Rails.logger.error "Error calculating file hash: #{e.message}"
    nil
  end

  def build_transfer_work_order
    transfer_detail_params = work_order_params[:work_order_transfer_detail_attributes]
    transfer_vessels_params = work_order_params[:work_order_transfer_vessels_attributes] || []
    
    work_order = @team.work_orders.build(
      type: WorkOrders::TransferWineBatchWorkOrder.name,
      title: work_order_params[:title],
      description: work_order_params[:description],
      target_date: work_order_params[:target_date],
      assignee_id: work_order_params[:assignee_id],
      status: work_order_params[:status] || 'pending',
      workable: nil
    )
    
    if transfer_detail_params.present?
      work_order.build_work_order_transfer_detail(
        transfer_type: transfer_detail_params[:transfer_type],
        fill_strategy: transfer_detail_params[:fill_strategy] || 'sequential',
        total_input_volume_liters: transfer_detail_params[:total_input_volume_liters],
        total_output_volume_liters: transfer_detail_params[:total_output_volume_liters],
        volume_loss: (transfer_detail_params[:volume_loss] || 0),
        notes: transfer_detail_params[:notes]
      )
      
      # Validate volume calculation during work order creation
      validate_transfer_volume_calculation!(transfer_detail_params)
    end
    
    transfer_vessels_params.each do |vessel_params|
      work_order.work_order_transfer_vessels.build(
        vessel_id: vessel_params[:vessel_id],
        wine_batch_id: vessel_params[:wine_batch_id],
        role: vessel_params[:role],
        volume_liters: vessel_params[:volume_liters],
        final_utilization: vessel_params[:final_utilization], # Fixed typo
        is_completed: false
      )
    end
    
    wine_batch_ids = transfer_vessels_params.map { |v| v[:wine_batch_id] }.compact.uniq
    wine_batch_ids.each do |wine_batch_id|
      wine_batch = WineBatch.find(wine_batch_id)
      work_order.work_order_wine_batches.build(
        wine_batch_id: wine_batch_id, 
        future_state: work_order_params[:future_state] || wine_batch.state, 
        old_state: wine_batch.state
      )
    end
    
    work_order
  end

  def validate_transfer_volume_calculation!(transfer_detail_params)
    input_liters = transfer_detail_params[:total_input_volume_liters].to_f
    output_liters = transfer_detail_params[:total_output_volume_liters].to_f
    volume_loss = (transfer_detail_params[:volume_loss] || 0).to_f
    
    if input_liters != (volume_loss + output_liters)
      raise ArgumentError, "Input liters (#{input_liters}L) does not match volume loss (#{volume_loss}L) + output liters (#{output_liters}L)"
    end
  end

  # Method to handle the addition, update, or deletion of additives
def handle_additives
  # Extract the incoming additives from the request
  incoming_additives = params.dig(:work_order, :additives_attributes) || []
  
  # Only process additives if additives_attributes is explicitly provided in the request
  # This prevents deleting additives when updating other work order attributes (like status)
  return unless params.dig(:work_order, :additives_attributes).present?
  # Step 1: Handle Additive Updates or Additions
  incoming_additives.each do |incoming_additive|
    puts "Processing incoming additive: #{incoming_additive.inspect}"
    # Check if an additive with the same type already exists (excluding the one being updated)
    existing_additive = @work_order.additives.find_by(additive_type: incoming_additive[:additive_type])

    if existing_additive
      # If the additive exists, update its attributes
      existing_additive.update(
        additive_amount: incoming_additive[:additive_amount],
        additive_unit: incoming_additive[:additive_unit],
        status: incoming_additive[:status]
      )
    else
      # If the additive does not exist, create a new one
      @work_order.additives.create!(
        additive_type: incoming_additive[:additive_type],
        additive_unit: incoming_additive[:additive_unit],
        additive_amount: incoming_additive[:additive_amount],
        status: incoming_additive[:status]
      )
    end
  end

  # Step 2: Handle Deletions (delete additives that are no longer in the request)
  existing_additives = @work_order.additives
  existing_additives.each do |existing_additive|
    puts "Checking existing additive for deletion: #{existing_additive.inspect}"
    # If the existing additive type is not in the incoming request, destroy it
    # Check by additive_type to be consistent with Step 1 matching logic
    unless incoming_additives.any? { |a| a[:additive_type] == existing_additive.additive_type }
      existing_additive.destroy!
    end
  end
end

  def build_transfer_service
    service = TransferService.new
    
    # Get transfer detail and vessels from the work order
    transfer_detail = @work_order.work_order_transfer_detail
    transfer_vessels = @work_order.work_order_transfer_vessels.includes(:vessel, :wine_batch)
    
    # Check if this is a rack_and_return transfer
    is_rack_and_return = transfer_detail&.transfer_type == 'rack_and_return'
    
    # Separate vessels by role
    source_transfer_vessels = transfer_vessels.select { |tv| tv.role == 'source' }
    destination_transfer_vessels = transfer_vessels.select { |tv| tv.role == 'destination' }
    temporary_transfer_vessels = transfer_vessels.select { |tv| tv.role == 'temporary' }
    
    # Extract vessel objects
    source_vessels = source_transfer_vessels.map(&:vessel)
    destination_vessels = destination_transfer_vessels.map(&:vessel)
    temporary_vessels = temporary_transfer_vessels.map(&:vessel)

    # Get wine batches involved
    wine_batches = transfer_vessels.map(&:wine_batch).compact.uniq

    # Build source volume hashes
    source_vessel_volumes = {}
    source_vessel_wine_batches = {}
    source_transfer_vessels.each do |tv|
      source_vessel_volumes[tv.vessel_id.to_s] = tv.volume_liters
      source_vessel_wine_batches[tv.vessel_id.to_s] = tv.wine_batch_id if tv.wine_batch_id
    end

    # Build destination volume hashes
    destination_vessel_volumes = {}
    destination_vessel_wine_batches = {}
    destination_vessel_final_utilization = {}
    destination_transfer_vessels.each do |tv|
        destination_vessel_volumes[tv.vessel_id.to_s] = tv.volume_liters
      destination_vessel_wine_batches[tv.vessel_id.to_s] = tv.wine_batch_id if tv.wine_batch_id
      destination_vessel_final_utilization[tv.vessel_id.to_s] = tv.final_utilization
    end

    # Build temporary volume hashes (for rack_and_return)
    temporary_vessel_volumes = {}
    temporary_vessel_wine_batches = {}
    temporary_transfer_vessels.each do |tv|
      temporary_vessel_volumes[tv.vessel_id.to_s] = tv.volume_liters
      temporary_vessel_wine_batches[tv.vessel_id.to_s] = tv.wine_batch_id if tv.wine_batch_id
    end

    # Calculate output liters
    output_liters = if transfer_detail&.transfer_type == 'topping_off'
      destination_vessel_volumes.values.sum
    else
      transfer_detail&.total_output_volume_liters || 0
    end

    # Create TransferService input
    input = TransferService::Input.new(
      user: current_user,
      wine_batches: wine_batches,
      source_vessels: source_vessels,
      destination_vessels: destination_vessels,
      temporary_vessels: temporary_vessels,
      new_wine_batch_state: @work_order.work_order_wine_batches.first&.future_state,
      input_liters: transfer_detail&.total_input_volume_liters || 0,
      output_liters: output_liters,
      volume_loss: transfer_detail&.volume_loss,
      transferred_at: Time.current,
      notes: transfer_detail&.notes,
      work_order: @work_order,
      transfer_type: transfer_detail&.transfer_type,
      fill_strategy: transfer_detail&.fill_strategy,
      source_vessel_volumes: source_vessel_volumes,
      source_vessel_wine_batches: source_vessel_wine_batches,
      destination_vessel_volumes: destination_vessel_volumes,
      destination_vessel_final_utilization: destination_vessel_final_utilization,
      destination_vessel_wine_batches: destination_vessel_wine_batches,
      temporary_vessel_volumes: temporary_vessel_volumes,
      temporary_vessel_wine_batches: temporary_vessel_wine_batches
    )
    
    # Execute the transfer
    service.create_transfer(input)
  end
end
