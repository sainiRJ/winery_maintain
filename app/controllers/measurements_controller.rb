class MeasurementsController < ApplicationController
  before_action :set_team
  before_action :set_measurement,
    only: [ :show, :update, :destroy ]
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :destroy ]

  def index
    @measurements =
    if params[:wine_batch_id]
      wine_batch = @team.wine_batches.find(params[:wine_batch_id])
      @wine_batch = wine_batch
      main_measurements = @team.measurements.where(measurable: wine_batch)
      
      # Include source wine batch measurements if source exists
      if wine_batch.source_wine_batch.present?
        source_measurements = @team.measurements.where(measurable: wine_batch.source_wine_batch)
        main_measurements = main_measurements.or(source_measurements)
      end
      
      main_measurements
    elsif params[:vineyard_block_id]
      @team.measurements.where(measurable: @team.vineyard_blocks.find(params[:vineyard_block_id]))
    elsif params[:vessel_id]
      @team.measurements.where(measurable: @team.vessels.find(params[:vessel_id]))
    elsif params[:user_id]
      @team.measurements.where(user: @team.users.find(params[:user_id]))
    else
      @team.measurements
    end
  # 🔍 Add wineBatchSearch filter
  if params[:wineBatchSearch].present?
    @measurements = @measurements.joins("JOIN wine_batches ON measurements.measurable_id = wine_batches.id AND measurements.measurable_type = 'WineBatch'")
                                 .where("wine_batches.name ILIKE ?", "%#{params[:wineBatchSearch]}%")
  end

  # Optionally add date filtering
  if params[:date].present?
    @measurements = @measurements.where("DATE(measured_at) = ?", params[:date])
  end
  @measurements = apply_sort(@measurements)
  @measurements = paginate(@measurements)

  render :index
  end

  def show
    render :show
  end

  def create
    @measurement = @team.measurements.build(measurement_params)
    @measurement.user = current_user

    if params[:work_order_id].present?
      work_order = @team.work_orders.find(params[:work_order_id])

      unless work_order.is_a?(WorkOrders::MeasurementWorkOrder)
        render_error "Work order must be a measurement work order",
          status: :unprocessable_entity
        return
      end

      if work_order.completed? || work_order.cancelled?
        render_error "Work order is already completed or cancelled",
          status: :unprocessable_entity
        return
      end

      unless work_order.validate_measurement(@measurement)
        if !params[:skip_missing] || @measurement.measurements.empty?
          render_error "Measurement does not satisfy work order requirements",
            status: :unprocessable_entity
          return
        end
      end

      @measurement.work_order = work_order
    end

    ApplicationRecord.transaction do
      if @measurement.save
        if @measurement.work_order.present?
          @measurement.work_order.update!(
            status: "completed",
            completer: current_user,
            completion_date: @measurement.measured_at
          )
        end
        render :show, status: :created
      else
        render_validation_errors(@measurement)
      end
    end
  end

  def destroy
    @measurement.destroy
    head :no_content
  end

  def supported
    @measurement_types = MeasurementType.all
    render :supported
  end

  def update
    if @measurement.update(update_measurement_params)
      render :show
    else
      render_validation_errors(@measurement)
    end
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_measurement
    @measurement = @team.measurements.find(params[:id])
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end

  def measurement_params
    permitted = params.require(:measurement).permit(
        :measurable_type,
        :measurable_id,
        :measured_at,
        :notes,
        :work_order_id,
        measurements: {}
    )

    # Convert measured_at from team timezone to UTC if present
    if permitted[:measured_at].present?
      converted_time = parse_time_in_team_timezone(permitted[:measured_at], @team)
      permitted[:measured_at] = converted_time if converted_time
    end

    # Handle polymorphic association
    if permitted[:measurable_type].present? && permitted[:measurable_id].present?
      # Validate that the measurable exists and belongs to the team
      case permitted[:measurable_type]
      when "WineBatch"
        @team.wine_batches.find(permitted[:measurable_id])
      when "VineyardBlock"
        @team.vineyard_blocks.find(permitted[:measurable_id])
      when "Vessel"
        @team.vessels.find(permitted[:measurable_id])
      else
        raise ActiveRecord::RecordNotFound, "Invalid measurable_type: #{permitted[:measurable_type]}"
      end
    else
      # For backward compatibility, try to infer from old parameters
      if params[:measurement]&.dig(:wine_batch_id).present?
        permitted[:measurable_type] = "WineBatch"
        permitted[:measurable_id] = params[:measurement][:wine_batch_id]
      elsif params[:measurement]&.dig(:vineyard_block_id).present?
        permitted[:measurable_type] = "VineyardBlock"
        permitted[:measurable_id] = params[:measurement][:vineyard_block_id]
      elsif params[:measurement]&.dig(:vessel_id).present?
        permitted[:measurable_type] = "Vessel"
        permitted[:measurable_id] = params[:measurement][:vessel_id]
      end
    end

    permitted
  end

  def update_measurement_params
    permitted = params.require(:measurement).permit(
        :measured_at,
        :notes,
        measurements: {}
    )

    # Convert measured_at from team timezone to UTC if present
    if permitted[:measured_at].present?
      converted_time = parse_time_in_team_timezone(permitted[:measured_at], @team)
      permitted[:measured_at] = converted_time if converted_time
    end

    permitted
  end
end
