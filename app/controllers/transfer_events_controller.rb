class TransferEventsController < ApplicationController
  before_action :set_team
  before_action :set_wine_batch,
    only: [ :index ]
  before_action :set_transfer_event,
    only: [ :show, :destroy ]
  before_action :authorize_team_member

  def index
    @transfer_events = if @wine_batch
      @wine_batch.transfer_events.includes(:user)
    else
      @team.transfer_events.includes(:user)
    end

    @transfer_events = apply_sort(@transfer_events)
    @transfer_events = paginate(@transfer_events)

    render :index
  end

  def show
    render :show
  end

  def create
    service = TransferService.new
    
    # Handle rack_and_return transfer type where destination becomes temporary and destination_allocation becomes destination
    is_rack_and_return = transfer_params[:transfer_type] == 'rack_and_return'
    
    # Extract IDs from new payload structure
    source_vessel_ids = transfer_params[:source].map { |s| s[:vessel_id] }
    
    if is_rack_and_return
      # For rack_and_return: destination becomes temporary, destination_allocation becomes destination
      destination_vessel_ids = transfer_params[:destination_allocation]&.map { |d| d[:vessel_id] } || []
      temporary_vessel_ids = transfer_params[:destination].map { |d| d[:vessel_id] }
    else
      # For regular transfers: use destination only (no temporary vessels)
      destination_vessel_ids = transfer_params[:destination].map { |d| d[:vessel_id] }
      temporary_vessel_ids = []
    end
    
    wine_batch_ids = transfer_params[:source].map { |s| s[:wine_batch_id] }.compact.uniq
    wine_batch_ids.concat(transfer_params[:destination].map { |d| d[:wine_batch_id] }.compact.uniq)
    wine_batch_ids.concat(transfer_params[:destination_allocation]&.map { |d| d[:wine_batch_id] }&.compact&.uniq || [])

    # Fetch entities from database
    wine_batches = @team.wine_batches.find(wine_batch_ids)
    source_vessels = @team.vessels.find(source_vessel_ids)
    destination_vessels = @team.vessels.find(destination_vessel_ids)
    temporary_vessels = temporary_vessel_ids.present? ? @team.vessels.find(temporary_vessel_ids) : []
    work_order = if transfer_params[:work_order_id]
      @team.work_orders.find(transfer_params[:work_order_id])
    end

    # Build volume hashes from new structure
    source_vessel_volumes = {}
    source_vessel_wine_batches = {}
    transfer_params[:source].each do |source_item|
      source_vessel_volumes[source_item[:vessel_id].to_s] = source_item[:volume].to_f
      source_vessel_wine_batches[source_item[:vessel_id].to_s] = source_item[:wine_batch_id] if source_item[:wine_batch_id]
    end

    destination_vessel_volumes = {}
    destination_vessel_wine_batches = {}
    destination_vessel_final_utilization = {}
    if is_rack_and_return
      # For rack_and_return: use destination_allocation as destination
      transfer_params[:destination_allocation]&.each do |dest_item|
        destination_vessel_volumes[dest_item[:vessel_id].to_s] = dest_item[:volume].to_f
        destination_vessel_final_utilization[dest_item[:vessel_id].to_s] = dest_item[:final_utilization].to_f
        destination_vessel_wine_batches[dest_item[:vessel_id].to_s] = dest_item[:wine_batch_id] if dest_item[:wine_batch_id]
      end
    else
      # For regular transfers: use destination as-is
      transfer_params[:destination].each do |dest_item|
        destination_vessel_volumes[dest_item[:vessel_id].to_s] = dest_item[:volume].to_f
        destination_vessel_final_utilization[dest_item[:vessel_id].to_s] = dest_item[:final_utilization].to_f
        destination_vessel_wine_batches[dest_item[:vessel_id].to_s] = dest_item[:wine_batch_id] if dest_item[:wine_batch_id]
      end
    end

    temporary_vessel_volumes = {}
    temporary_vessel_wine_batches = {}
    if is_rack_and_return
      # For rack_and_return: use destination as temporary
      transfer_params[:destination].each do |temp_item|
        temporary_vessel_volumes[temp_item[:vessel_id].to_s] = temp_item[:volume].to_f
        temporary_vessel_wine_batches[temp_item[:vessel_id].to_s] = temp_item[:wine_batch_id] if temp_item[:wine_batch_id]
      end
    end
    input = TransferService::Input.new(
      user: current_user,
      wine_batches: wine_batches,
      source_vessels: source_vessels,
      destination_vessels: destination_vessels,
      temporary_vessels: temporary_vessels,
      new_wine_batch_state: transfer_params[:new_wine_batch_state],
      transferred_at: transfer_params[:transferred_at],
      input_liters: transfer_params[:input_liters],
      output_liters: transfer_params[:output_liters],
      volume_loss: transfer_params[:volume_loss],
      work_order: work_order,
      press_juice: transfer_params[:press_juice],
      free_run_juice: transfer_params[:free_run_juice],
      notes: transfer_params[:notes],
      transfer_type: transfer_params[:transfer_type] || 'direct',
      fill_strategy: transfer_params[:fill_strategy] || 'sequential',
      source_vessel_volumes: source_vessel_volumes,
      source_vessel_wine_batches: source_vessel_wine_batches,
      destination_vessel_volumes: destination_vessel_volumes,
      destination_vessel_final_utilization: destination_vessel_final_utilization,
      destination_vessel_wine_batches: destination_vessel_wine_batches,
      temporary_vessel_volumes: temporary_vessel_volumes,
      temporary_vessel_wine_batches: temporary_vessel_wine_batches
    )

      result = service.create_transfer(input)
      @transfer_event = result.transfer_event
      render :show, status: :created
  end

  def update
    if @transfer_event.update(transfer_event_params)
      render :show
    else
      render_validation_errors(@transfer_event)
    end
  end

  def destroy
    @transfer_event.destroy
    head :no_content
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_wine_batch
    @wine_batch = @team.wine_batches.find(params[:wine_batch_id]) if params[:wine_batch_id]
  end

  def set_transfer_event
    @transfer_event = @team.transfer_events.includes(:user).find(params[:id])
  end

  def transfer_params
    params.require(:transfer_event).permit(
      :new_wine_batch_state,
      :transferred_at,
      :input_liters,
      :output_liters,
      :volume_loss,
      :notes,
      :work_order_id,
      :press_juice,
      :free_run_juice,
      :transfer_type,
      :fill_strategy,
      source: [:vessel_id, :wine_batch_id, :volume],
      destination: [:vessel_id, :wine_batch_id, :volume, :final_utilization],
      destination_allocation: [:vessel_id, :wine_batch_id, :volume, :final_utilization]
    ).tap do |whitelisted|
      whitelisted[:input_liters] = whitelisted[:input_liters].to_f if whitelisted[:input_liters].present?
      whitelisted[:output_liters] = whitelisted[:output_liters].to_f if whitelisted[:output_liters].present?
      whitelisted[:volume_loss] = whitelisted[:volume_loss].to_f if whitelisted[:volume_loss].present?
    end
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end
end
