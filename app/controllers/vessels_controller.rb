class VesselsController < ApplicationController
  before_action :set_team
  before_action :set_vessel,
    only: [ :show, :update, :destroy ]
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :create, :update, :destroy ]

  def index
    if params[:summary].present?
      render json: vessel_availability_summary
      return
    end

    @vessels = @team.vessels
    @vessels = @vessels.where(vessel_type: params[:type]) if params[:type].present?
    @vessels = @vessels.where("name ILIKE ?", "%#{params[:name]}%") if params[:name].present?


    if params[:status].present?
      case params[:status]
      when "available"
        @vessels = @vessels.available
      when "partial"
        @vessels = @vessels.partial
      when "full"
        @vessels = @vessels.full
      end
    end

    @vessels = apply_sort(@vessels)
    @vessels = paginate(@vessels)

    render :index
  end

  def show
    render :show
  end

  def create
    quantity = params.dig(:vessel, :quantity)&.to_i || 1
    created_vessels = []

    quantity.times do |index|
      vessel_params = create_vessel_params

      if quantity > 1 && vessel_params[:name].present?
        vessel_params[:name] = "#{vessel_params[:name]} #{index + 1}"
      end

      vessel = @team.vessels.build(vessel_params)

      if vessel.save
        created_vessels << vessel
      else
        created_vessels.each(&:destroy)
        render_validation_errors(vessel)
        return
      end
    end

    if created_vessels.length == 1
      @vessel = created_vessels.first
      render :show, status: :created
    else
      render json: {
        vessels: created_vessels.map { |v| v.as_json(include: :current_wine_batch) },
        count: created_vessels.length
      }, status: :created
    end
  end

  def update
    if @vessel.update(update_vessel_params)
      render :show
    else
      render_validation_errors(@vessel)
    end
  end

  def destroy
    if @vessel.current_wine_batch.present?
      render_error "Cannot delete vessel while it's in use"
    else
      @vessel.destroy
      head :no_content
    end
  end

  private

  def vessel_availability_summary
    types = {
      "tank" => "fermentation_tank",
      "barrel" => "oak_barrel"
    }
    summary = {}
    types.each do |label, vessel_type|
      vessels = @team.vessels.where(vessel_type: vessel_type)
      available = vessels.available.count
      partial = vessels.partial.count
      full = vessels.full.count
      summary[label.pluralize.to_sym] = {
        total: vessels.count,
        available: available,
        partial: partial,
        full: full
      }
    end
    summary
  end

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_vessel
    @vessel = @team.vessels.find(params[:id])
  end

  def create_vessel_params
    params.require(:vessel).permit(
      :name,
      :vessel_type,
      :capacity_liters,
      :location,
      :additional_notes,
      :can_ferment,
      :can_age,
      :can_blend,
      :can_store,
      properties: vessel_type_properties
    )
  end

  def update_vessel_params
    # Note: vessel_type not permitted in updates
    # TODO: Check that update isn't modifying vessel type to something
    # incompatible with currently held wine batch, if any (or, more simply, can
    # only be modified if currently empty.)
    params.require(:vessel).permit(
      :name,
      :code,
      :capacity_liters,
      :location,
      :additional_notes,
      :can_ferment,
      :can_age,
      :can_blend,
      :can_store,
      properties: vessel_type_properties
    )
  end

  def vessel_type_properties
    # For create, use the requested type
    # For update, use the existing vessel's type
    type = if action_name == "create"
      params.dig(:vessel, :vessel_type)&.to_s
    else
      @vessel&.vessel_type
    end

    case type
    when "oak_barrel"
      [ :oak_type, :cooper, :barrel_age ]
    when "fermentation_tank"
      [ :tank_type ]
    else
      []
    end
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end
end
