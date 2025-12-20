class BottlingEventsController < ApplicationController
  before_action :set_team
  before_action :set_bottling_event,
    only: [ :show, :update, :destroy ]
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :create, :update, :destroy ]

  def index
    @bottling_events = @team.bottling_events
    @bottling_events = apply_sort(@bottling_events)
    @bottling_events = paginate(@bottling_events)

    render :index
  end

  def show
    render :show
  end

  def create
    service = BottlingService.new
    
    # Validate wine profile before creating service input
    wine_profile = find_wine_profile(bottling_params[:wine_profile_id])
    if wine_profile.nil? && bottling_params[:wine_profile_id].present?
      render_error "Wine profile not found", status: :not_found
      return
    end

    input = BottlingService::Input.new(
      user: current_user,
      wine_batch_ids: bottling_params[:wine_batch_ids],
      wine_profile: wine_profile,
      vessel_data: bottling_params[:vessel_data],
      container_data: bottling_params[:container_data],
      name: bottling_params[:name],
      bottled_at: bottling_params[:bottled_at],
      work_order: find_work_order(bottling_params[:work_order_id]),
      volume_loss: bottling_params[:volume_loss],
      notes: bottling_params[:notes]
    )

    result = service.create_bottling(input)
    @bottling_event = result.bottling_event
    render :show, status: :created
  rescue ActiveRecord::RecordInvalid => e
    render_error e.message, status: :unprocessable_entity
  rescue ArgumentError => e
    render_error e.message, status: :unprocessable_entity
  end

  def update
    if @bottling_event.update(bottling_event_params)
      render :show
    else
      render_validation_errors(@bottling_event)
    end
  end

  def destroy
    @bottling_event.destroy
    head :no_content
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_bottling_event
    @bottling_event = @team.bottling_events.find(params[:id])
  end

  def bottling_params
    whitelisted = params.require(:bottling_event).permit(
      :wine_profile_id,
      :name,
      :bottled_at,
      :work_order_id,
      :volume_loss,
      :notes,
      wine_batch_ids: [],
      vessel_data: [
        :vessel_id,
        :wine_batch_id,
        :bottling_volume_liters
      ],
      container_data: [
        :wine_batch_id,
        :container_type,
        :size,
        :size_unit,
        :total_volume_liters,
        :volume_unit,
        :quantity
      ]
    )
    
    # Convert to regular Ruby hashes after permission check
    whitelisted = whitelisted.to_h.deep_symbolize_keys
    
    # Convert numeric fields
    whitelisted[:volume_loss] = whitelisted[:volume_loss].to_d if whitelisted[:volume_loss].present?
    
    whitelisted[:vessel_data]&.each do |vessel|
      vessel[:vessel_id] = vessel[:vessel_id].to_i if vessel[:vessel_id].present?
      vessel[:wine_batch_id] = vessel[:wine_batch_id].to_i if vessel[:wine_batch_id].present?
      vessel[:bottling_volume_liters] = vessel[:bottling_volume_liters].to_d if vessel[:bottling_volume_liters].present?
    end
    
    whitelisted[:container_data]&.each do |container|
      container[:wine_batch_id] = container[:wine_batch_id].to_i if container[:wine_batch_id].present?
      container[:size] = container[:size].to_d if container[:size].present?
      container[:total_volume_liters] = container[:total_volume_liters].to_d if container[:total_volume_liters].present?
      container[:quantity] = container[:quantity].to_i if container[:quantity].present?
      # Normalize units for consistency
      container[:size_unit] = normalize_size_unit(container[:size_unit]) if container.key?(:size_unit)
      # Handle various inputs for volume_unit; coerce to liters/gallons and convert value if needed
      if container.key?(:volume_unit)
        normalized_volume_unit = normalize_volume_unit(container[:volume_unit])
        if normalized_volume_unit == "liters"
          # If the caller specified milliliters (or aliases), convert value to liters
          if volume_unit_was_milliliters?(container[:volume_unit]) && container[:total_volume_liters].present?
            container[:total_volume_liters] = (container[:total_volume_liters] / 1000.0)
          end
        end
        container[:volume_unit] = normalized_volume_unit
      end
    end
    
    whitelisted
  end

  def bottling_event_params
    # Allow updating bottled_at and notes
    params.require(:bottling_event).permit(:bottled_at, :notes)
  end

  def find_wine_profile(profile_id)
    return nil unless profile_id.present?
    @team.wine_profiles.find(profile_id)
  end

  def find_work_order(work_order_id)
    return nil unless work_order_id.present?
    @team.work_orders.find(work_order_id)
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end

  def normalize_size_unit(value)
    return nil unless value.present?
    unit = value.to_s.strip.downcase
    return "ml" if %w[ml milliliter milliliters].include?(unit)
    return "l" if %w[l liter liters litre litres].include?(unit)
    unit
  end

  def normalize_volume_unit(value)
    return nil unless value.present?
    unit = value.to_s.strip.downcase
    return "liters" if %w[l liter liters litre litres ml milliliter milliliters].include?(unit)
    return "gallons" if %w[gallon gallons gal].include?(unit)
    unit
  end

  def volume_unit_was_milliliters?(value)
    return false unless value.present?
    unit = value.to_s.strip.downcase
    %w[ml milliliter milliliters].include?(unit)
  end
end
