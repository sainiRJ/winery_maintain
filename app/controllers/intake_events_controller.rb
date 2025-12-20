class IntakeEventsController < ApplicationController
  before_action :set_team
  before_action :set_vineyard_block,
    only: [ :index ],
    if: -> { params[:vineyard_block_id].present? }
  before_action :set_wine_batch,
    only: [ :show ],
    if: -> { params[:wine_batch_id].present? }
  before_action :set_intake_event,
    only: [ :show, :update, :destroy ],
    unless: -> { params[:wine_batch_id].present? }
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :create, :update, :destroy ]
  before_action :authorize_team_member,
    only: [ :calculate_juice_quantity ]

  def index
    @intake_events = if @vineyard_block
      @vineyard_block.intake_events
    else
      @team.intake_events
    end

    @intake_events = apply_sort(@intake_events)
    @intake_events = paginate(@intake_events)

    render :index
  end

  def show
    @intake_event = if @wine_batch
      @wine_batch.intake_event
    else
      @intake_event
    end

    render :show
  end

  def create
    service = IntakeService.new
    vineyard_blocks_data = intake_params[:vineyard_blocks].map do |block_params|
      vineyard_block = @team.vineyard_blocks.find(block_params[:vineyard_block_id])
      {
        vineyard_block: vineyard_block,
        percentage_quantity: block_params[:percentage_quantity],
        berry_weight: block_params[:berry_weight],
        cluster_weight: block_params[:cluster_weight],
        fruit_condition: block_params[:fruit_condition]
      }
    end

    # Get vessels and add quantity_liters to each vessel
    vessels = intake_params[:vessels].map do |vessel_params|
      vessel = @team.vessels.find(vessel_params[:vessel_id])
      {
        vessel: vessel,
        quantity_liters: vessel_params[:quantity_liters]
      }
    end
    wine_profile = if intake_params[:wine_profile_id]
      @team.wine_profiles.find(intake_params[:wine_profile_id])
    end
    work_order = if intake_params[:work_order_id]
      @team.work_orders.find(intake_params[:work_order_id])
    end

    input = IntakeService::Input.new(
      user: current_user,
      vineyard_blocks_data: vineyard_blocks_data,
      vessels: vessels,
      wine_profile:,
      vintage_year: intake_params[:vintage_year],
      quantity_kg: intake_params[:quantity_kg],
      quantity_liters: intake_params[:quantity_liters],
      name: intake_params[:name],
      intake_at: intake_params[:intake_at],
      work_order:,
      total_juice_quantity: intake_params[:total_juice_quantity],
      free_run_juice_quantity: intake_params[:free_run_juice_quantity],
      state: intake_params[:state]
    )

    result = service.create_intake(input)
    @intake_event = result.intake_event
    
    render :show, status: :created
  end

  def update
    if @intake_event.update(intake_params)
      render :show
    else
      render_validation_errors(@intake_event)
    end
  end

  def destroy
    @intake_event.destroy
    head :no_content
  end

  def calculate_juice_quantity
    service = JuiceQuantityCalculationService.new
    
    vineyard_blocks_data = calculate_juice_params[:vineyard_blocks].map do |block_params|
      vineyard_block = @team.vineyard_blocks.find(block_params[:vineyard_block_id])
      {
        vineyard_block: vineyard_block,
        percentage_quantity: block_params[:percentage_quantity],
        berry_weight: block_params[:berry_weight],
        cluster_weight: block_params[:cluster_weight],
        fruit_condition: block_params[:fruit_condition]
      }
    end
    
    input = JuiceQuantityCalculationService::Input.new(
      quantity_kg: calculate_juice_params[:quantity_kg],
      vineyard_blocks_data: vineyard_blocks_data
    )
    
    result = service.calculate(input)
    
    render json: {
      estimated_juice_yield: result.estimated_juice_yield,
      breakdown: result.breakdown
    }
  rescue JuiceQuantityCalculationService::Error, ArgumentError => e
    render json: { errors: [e.message] }, status: :bad_request
  rescue ActiveRecord::RecordNotFound => e
    render json: { errors: ["Vineyard block not found"] }, status: :not_found
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_vineyard_block
    @vineyard_block = @team.vineyard_blocks.find(params[:vineyard_block_id])
  end

  def set_wine_batch
    @wine_batch = @team.wine_batches.find(params[:wine_batch_id])
  end

  def set_intake_event
    @intake_event = @team.intake_events.find(params[:id])
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end

  def intake_params
    params.require(:intake_event).permit(
      :vintage_year,
      :quantity_kg,
      :quantity_liters,
      :name,
      :wine_profile_id,
      :work_order_id,
      :intake_at,
      :total_juice_quantity,
      :free_run_juice_quantity,
      :state,
      vineyard_blocks: [
        :vineyard_block_id,
        :percentage_quantity,
        :berry_weight,
        :cluster_weight,
        :fruit_condition
      ],
      vessels: [
        :vessel_id,
        :quantity_liters
      ]
    ).tap do |whitelisted|
      whitelisted[:quantity_kg] = whitelisted[:quantity_kg].to_f if whitelisted[:quantity_kg].present?
      whitelisted[:quantity_liters] = whitelisted[:quantity_liters].to_f if whitelisted[:quantity_liters].present?
      whitelisted[:total_juice_quantity] = whitelisted[:total_juice_quantity].to_f if whitelisted[:total_juice_quantity].present?
      whitelisted[:free_run_juice_quantity] = whitelisted[:free_run_juice_quantity].to_f if whitelisted[:free_run_juice_quantity].present?
      
      if whitelisted[:vineyard_blocks].present?
        whitelisted[:vineyard_blocks].each do |block|
          block[:percentage_quantity] = block[:percentage_quantity].to_f if block[:percentage_quantity].present?
          block[:berry_weight] = block[:berry_weight].to_f if block[:berry_weight].present?
          block[:cluster_weight] = block[:cluster_weight].to_f if block[:cluster_weight].present?
        end
      end
      
      if whitelisted[:vessels].present?
        whitelisted[:vessels].each do |vessel|
          vessel[:quantity_liters] = vessel[:quantity_liters].to_f if vessel[:quantity_liters].present?
        end
      end
    end
  end

  def calculate_juice_params
    params.require(:calculation).permit(
      :quantity_kg,
      vineyard_blocks: [
        :vineyard_block_id,
        :percentage_quantity,
        :berry_weight,
        :cluster_weight,
        :fruit_condition
      ]
    ).tap do |whitelisted|
      whitelisted[:quantity_kg] = whitelisted[:quantity_kg].to_f if whitelisted[:quantity_kg].present?
      
      if whitelisted[:vineyard_blocks].present?
        whitelisted[:vineyard_blocks].each do |block|
          block[:percentage_quantity] = block[:percentage_quantity].to_f if block[:percentage_quantity].present?
          block[:berry_weight] = block[:berry_weight].to_f if block[:berry_weight].present?
          block[:cluster_weight] = block[:cluster_weight].to_f if block[:cluster_weight].present?
        end
      end
    end
  end
end
