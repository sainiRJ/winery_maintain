class WineBatchSplitsController < ApplicationController
  before_action :set_team
  before_action :set_wine_batch_split,
    only: [ :show, :destroy ]
  # Note: save_as_draft handles both create and update, so we don't need a before_action
  # It will find or create the draft automatically
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :create, :destroy, :save_as_draft ]

  def index
    @wine_batch_splits = @team.wine_batch_splits.finalized
    @wine_batch_splits = @wine_batch_splits.where(source_wine_batch_id: params[:source_wine_batch_id]) if params[:source_wine_batch_id]
    @wine_batch_splits = apply_sort(@wine_batch_splits)
    @wine_batch_splits = paginate(@wine_batch_splits)

    render :index
  end

  def show
    render :show
  end

  def draft
    # Fetch draft for a specific source wine batch
    # wine_batch_id comes from route parameter :wine_batch_id
    source_wine_batch_id = params[:wine_batch_id]
    
    unless source_wine_batch_id.present?
      return render json: { 
        draft: nil,
        has_draft: false,
        message: "wine_batch_id is required" 
      }, status: :bad_request
    end

    # Verify source batch belongs to team
    source_batch = @team.wine_batches.find_by(id: source_wine_batch_id)
    unless source_batch
      return render json: { 
        draft: nil,
        has_draft: false,
        message: "Wine batch not found" 
      }, status: :not_found
    end

    # Find draft for this source batch (using WineBatchSplit with is_draft: true)
    draft = WineBatchSplit
      .joins(:source_wine_batch)
      .where(wine_batches: { team_id: @team.id })
      .where(source_wine_batch_id: source_wine_batch_id, is_draft: true)
      .order(updated_at: :desc)
      .first

    if draft
      # Reconstruct draft_data from normalized tables
      draft_data = build_draft_data_from_split(draft)
      
      render json: {
        draft: {
          id: draft.id,
          reason: draft.reason,
          new_state: draft.new_state,
          split_at: draft.split_at,
          total_volume_liters: draft.total_volume_liters,
          volume_loss: draft.volume_loss,
          draft_data: draft_data,
          updated_at: draft.updated_at,
          source_wine_batch_id: draft.source_wine_batch_id
        },
        has_draft: true
      }
    else
      render json: {
        draft: nil,
        has_draft: false,
        message: "No draft found for this wine batch"
      }
    end
  end

  def create
    service = WineBatchSplitService.new
    source_batch = @team.wine_batches.find(split_params[:source_wine_batch_id])

    # Check if there's an existing draft for this source batch
    existing_draft = WineBatchSplit
      .joins(:source_wine_batch)
      .where(wine_batches: { team_id: @team.id })
      .where(source_wine_batch_id: source_batch.id, is_draft: true)
      .order(updated_at: :desc)
      .first

    # Parse split batches data - handle both array and hash formats
    split_batches_data = if split_params[:split_batches_data].is_a?(Array)
      split_params[:split_batches_data].map do |batch_data|
        # Parse vessels array
        vessels_data = batch_data[:vessels] || batch_data["vessels"] || []
        vessel_ids = []
        current_volumes = []
        
        vessels_data.each do |vessel_data|
          vessel_id = vessel_data[:id] || vessel_data["id"]
          vessel_volume = vessel_data[:volume_liters] || vessel_data["volume_liters"]
          if vessel_id.present?
            vessel_ids << vessel_id.to_i
            current_volumes << (vessel_volume.to_f if vessel_volume.present?)
          end
        end
        
        {
          name: batch_data[:name] || batch_data["name"],
          volume_liters: batch_data[:volume_liters] || batch_data["volume_liters"],
          vessel_ids: vessel_ids,
          vessels: vessels_data # Keep vessels data for volume loss calculation
        }
      end
    else
      # Handle hash format if needed
      []
    end

    # Calculate volume_loss: previous vessel volumes - current volumes from API
    calculated_volume_loss = calculate_volume_loss(split_batches_data, source_batch)
    volume_loss = split_params[:volume_loss] || calculated_volume_loss

    # If draft exists, convert it to final split
    if existing_draft && split_batches_data.present?
      convert_draft_to_split(existing_draft, split_batches_data, service, source_batch, volume_loss)
    else
      # Delete draft if exists but no split data provided
      if existing_draft
        Rails.logger.info "Deleting draft #{existing_draft.id} for source wine batch #{source_batch.id} before creating split"
        existing_draft.destroy
      end

      input = WineBatchSplitService::Input.new(
        team: @team,
        user: current_user,
        source_wine_batch: source_batch,
        split_batches_data: split_batches_data,
        split_at: split_params[:split_at],
        new_state: split_params[:new_state],
        reason: split_params[:reason],
        volume_loss: volume_loss
      )

      result = service.create_split(input)
      @wine_batch_split = result.wine_batch_split
    end
    
    render :show, status: :created
  end

  def destroy
    @wine_batch_split.destroy
    head :no_content
  end

  def save_as_draft
    # Handle frontend data structure - always expect splitFormData wrapper
    split_form_data = params[:splitFormData] || params
    
    # Check if new format with split_batches_data is provided
    split_batches_data = split_form_data[:split_batches_data] || split_form_data["split_batches_data"]
    
    # Map frontend fields to backend fields
    source_wine_batch_id = split_form_data[:wine_batch_id] || split_form_data["wine_batch_id"] || split_form_data[:source_wine_batch_id] || split_form_data["source_wine_batch_id"]
    splited_date_time = split_form_data[:splited_date_time] || split_form_data["splited_date_time"]
    new_wine_batch_state = split_form_data[:new_wine_batch_state] || split_form_data["new_wine_batch_state"]
    reason_split = split_form_data[:reason_split] || split_form_data["reason_split"]
    number_of_splites = split_form_data[:number_of_splites] || split_form_data["number_of_splites"]
    split_batch_names = split_form_data[:split_batch_names] || split_form_data["split_batch_names"] || []
    total_volume_liters = split_form_data[:total_volume_liters] || split_form_data["total_volume_liters"]
    vessel_map_wine_batches = split_form_data[:vessel_map_wine_batches] || split_form_data["vessel_map_wine_batches"] || {}
    allocated_volume_liters = split_form_data[:allocated_volume_liters] || split_form_data["allocated_volume_liters"]
    volume_loss = split_form_data[:volume_loss] || split_form_data["volume_loss"]

    # Validate required fields
    unless source_wine_batch_id.present?
      return render json: { errors: ["wine_batch_id is required"] }, status: :bad_request
    end
    
    source_wine_batch = @team.wine_batches.find(source_wine_batch_id)
    
    # Find or create draft - works for both collection and member routes
    existing_draft = if params[:id].present?
      # Member route: find existing draft by ID
      WineBatchSplit
        .joins(:source_wine_batch)
        .where(wine_batches: { team_id: @team.id })
        .where(id: params[:id], is_draft: true)
        .first
    else
      # Collection route: find existing draft for this source batch
      WineBatchSplit
        .joins(:source_wine_batch)
        .where(wine_batches: { team_id: @team.id })
        .where(source_wine_batch_id: source_wine_batch_id, is_draft: true)
        .order(updated_at: :desc)
        .first
    end
    
    # Initialize draft_split variable before transaction
    draft_split = nil
    
    ActiveRecord::Base.transaction do
      # Build split batches data structure
      split_batches_map = {}
      
      # Prioritize split_batches_data if provided (newer format with structured data)
      if split_batches_data.present? && split_batches_data.is_a?(Array)
        split_batches_data.each do |batch_data|
          batch_name = batch_data[:name] || batch_data["name"]
          next if batch_name.blank?
          
          # Extract vessel IDs from vessels array
          vessel_ids = []
          vessels_array = batch_data[:vessels] || batch_data["vessels"] || []
          vessels_array.each do |vessel_data|
            vessel_id = vessel_data[:id] || vessel_data["id"]
            vessel_ids << vessel_id.to_i if vessel_id.present?
          end
          
          # Get volume from batch_data, fallback to summing vessel volumes
          volume_liters = if batch_data[:volume_liters].present? || batch_data["volume_liters"].present?
            (batch_data[:volume_liters] || batch_data["volume_liters"]).to_f
          elsif vessels_array.present?
            # Sum volumes from vessels if provided
            vessels_array.sum { |v| (v[:volume] || v["volume"] || 0).to_f }
          else
            0
          end
          
          split_batches_map[batch_name] = {
            name: batch_name,
            vessel_ids: vessel_ids,
            volume_liters: volume_liters
          }
        end
      else
        # Fallback to legacy format: build from split_batch_names and vessel_map_wine_batches
        if split_batch_names.present?
          split_batch_names.each do |batch_name|
            split_batches_map[batch_name] = {
              name: batch_name,
              vessel_ids: [],
              volume_liters: 0
            }
          end
        end
        
        # Map vessels to split batches
        if vessel_map_wine_batches.present?
          vessel_map_wine_batches.each do |vessel_id, batch_name|
            if split_batches_map[batch_name]
              split_batches_map[batch_name][:vessel_ids] << vessel_id.to_i
            end
          end
        end
        
        # Calculate volumes from assigned vessels first
        # Sum up utilized_quantity_liters from all vessels assigned to each batch
        split_batches_map.each do |batch_name, batch_data|
          if batch_data[:vessel_ids].present?
            vessels = @team.vessels.where(id: batch_data[:vessel_ids])
            total_volume = vessels.sum { |vessel| vessel.utilized_quantity_liters || 0 }
            batch_data[:volume_liters] = total_volume
          end
        end
        
        # Override with explicit volumes from allocated_volume_liters if provided
        # This allows manual override of calculated volumes
        if allocated_volume_liters.present? && split_batch_names.present?
          if allocated_volume_liters.is_a?(Hash)
            # Hash: map batch names to volumes (explicit volumes override calculated volumes)
            allocated_volume_liters.each do |batch_name, volume|
              if split_batches_map[batch_name]
                split_batches_map[batch_name][:volume_liters] = volume.to_f
              end
            end
          elsif allocated_volume_liters.is_a?(Array) && split_batch_names.length == allocated_volume_liters.length
            # Array: match by index (explicit volumes override calculated volumes)
            split_batch_names.each_with_index do |batch_name, index|
              if split_batches_map[batch_name]
                split_batches_map[batch_name][:volume_liters] = allocated_volume_liters[index].to_f
              end
            end
          end
        end
      end
      
      # Create or update draft WineBatchSplit
      # For drafts, allow nil split_at and 0 total_volume_liters
      split_at = if splited_date_time.present?
        Time.parse(splited_date_time)
      elsif existing_draft&.split_at.present?
        existing_draft.split_at
      else
        nil # Allow nil for drafts
      end
      
      # Calculate total_volume_liters from sum of all batch volumes
      # Use explicit total_volume_liters if provided, otherwise sum from batches
      total_vol = if total_volume_liters.present?
        total_volume_liters.to_f
      elsif split_batches_map.present?
        # Sum volumes from all batches
        split_batches_map.values.sum { |batch_data| batch_data[:volume_liters] || 0 }
      elsif existing_draft&.total_volume_liters.present?
        existing_draft.total_volume_liters
      else
        0 # Allow 0 for drafts
      end
      
      if existing_draft
        existing_draft.update!(
          split_at: split_at,
          new_state: new_wine_batch_state || existing_draft.new_state,
          reason: reason_split || existing_draft.reason,
          total_volume_liters: total_vol,
          volume_loss: volume_loss.present? ? volume_loss.to_f : existing_draft.volume_loss
        )
        draft_split = existing_draft
        
        # Clear existing batches and vessels
        existing_draft.wine_batch_split_batches.destroy_all
      else
        draft_split = WineBatchSplit.create!(
          source_wine_batch: source_wine_batch,
          user: current_user,
          split_at: split_at,
          new_state: new_wine_batch_state,
          reason: reason_split,
          total_volume_liters: total_vol,
          volume_loss: volume_loss.present? ? volume_loss.to_f : nil,
          is_draft: true
        )
      end
      
      # Create wine_batch_split_batches and wine_batch_split_vessels only if we have data
      if split_batches_map.present? && split_batches_map.values.present?
        split_batches_map.values.each do |batch_data|
          # Skip if name is empty (allow empty batches in drafts)
          next if batch_data[:name].blank?
          
          split_batch = draft_split.wine_batch_split_batches.create!(
            name: batch_data[:name],
            volume_liters: batch_data[:volume_liters] || 0, # Allow 0 for drafts
            wine_batch_id: nil # Drafts don't have wine_batch_id yet
          )
          
          # Create vessel associations
          if batch_data[:vessel_ids].present?
            batch_data[:vessel_ids].each do |vessel_id|
              vessel = @team.vessels.find_by(id: vessel_id)
              if vessel
                split_batch.wine_batch_split_vessels.create!(vessel: vessel)
              end
            end
          end
        end
      end
    end
    
    # Ensure draft was created/updated successfully
    unless draft_split && draft_split.persisted?
      raise ActiveRecord::RecordInvalid.new(draft_split) if draft_split
      raise StandardError, "Failed to create or update draft"
    end
    
    # Reconstruct draft_data for response
    draft_data = build_draft_data_from_split(draft_split)
    
    render json: {
      wine_batch_split: {
        id: draft_split.id,
        reason: draft_split.reason,
        new_state: draft_split.new_state,
        split_at: draft_split.split_at,
        total_volume_liters: draft_split.total_volume_liters,
        volume_loss: draft_split.volume_loss,
        is_draft: true, # Always true for drafts, kept for API compatibility
        draft_data: draft_data,
        updated_at: draft_split.updated_at,
        source_wine_batch_id: draft_split.source_wine_batch_id
      }
    }
  rescue ActiveRecord::RecordNotFound => e
    Rails.logger.error "Record not found: #{e.message}"
    render json: { errors: ["Record not found: #{e.message}"] }, status: :not_found
    return
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error "Draft save validation error: #{e.record.errors.full_messages}"
    render json: {
      errors: e.record.errors.full_messages
    }, status: :unprocessable_entity
    return
  rescue => e
    Rails.logger.error "Draft save error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")
    render json: {
      error: "Failed to save draft: #{e.message}"
    }, status: :unprocessable_entity
    return
  end


  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_wine_batch_split
    # Find through source_wine_batch to ensure it belongs to the team
    @wine_batch_split = WineBatchSplit.joins(:source_wine_batch)
      .where(wine_batches: { team_id: @team.id })
      .find(params[:id])
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end

  def split_params
    params.require(:wine_batch_split).permit(
      :source_wine_batch_id,
      :split_at,
      :new_state,
      :reason,
      :volume_loss,
      split_batches_data: [
        :name,
        :volume_liters,
        vessels: [ :id, :volume_liters ]
      ]
      ).tap do |whitelisted|
      if whitelisted[:split_batches_data].present?
        whitelisted[:split_batches_data].each do |batch_data|
          # Convert volume_liters to float, handling 0 values correctly
          # Use != nil to check for presence, not .present? which treats 0 as false
          if batch_data[:volume_liters] != nil
            batch_data[:volume_liters] = batch_data[:volume_liters].to_f
          end
          batch_data[:vessel_ids] = Array(batch_data[:vessel_ids]).map(&:to_i) if batch_data[:vessel_ids].present?
        end
      end
      whitelisted[:split_at] = Time.parse(whitelisted[:split_at]) if whitelisted[:split_at].present?
    end
  end

  # Calculate volume loss: previous vessel volumes - current volumes from API
  # @param split_batches_data [Array<Hash>] Array of batch data with vessels array
  # @param source_batch [WineBatch] The source wine batch
  # @return [Float, nil] Calculated volume loss, or nil if no vessels
  def calculate_volume_loss(split_batches_data, source_batch)
    return nil unless split_batches_data.present? && split_batches_data.is_a?(Array)
    
    # Collect all vessel IDs and their current volumes from API
    vessel_id_to_current_volume = {}
    all_vessel_ids = []
    
    split_batches_data.each do |batch_data|
      vessels_data = batch_data[:vessels] || batch_data["vessels"] || []
      vessels_data.each do |vessel_data|
        vessel_id_raw = vessel_data[:id] || vessel_data["id"]
        next unless vessel_id_raw.present?
        
        vessel_id = vessel_id_raw.to_i
        next unless vessel_id > 0
        
        current_volume = vessel_data[:volume_liters] || vessel_data["volume_liters"]
        all_vessel_ids << vessel_id
        vessel_id_to_current_volume[vessel_id] = current_volume.present? ? current_volume.to_f : 0.0
      end
    end
    
    return nil if all_vessel_ids.empty?
    
    # Fetch previous volumes from vessels (utilized_quantity_liters)
    vessels = @team.vessels.where(id: all_vessel_ids.uniq)
    previous_volume_total = vessels.sum { |vessel| vessel.utilized_quantity_liters || 0 }
    
    # Sum current volumes from API
    current_volume_total = vessel_id_to_current_volume.values.sum
    
    # Calculate volume loss: previous - current
    volume_loss = previous_volume_total - current_volume_total
    
    # Return nil if volume_loss is 0 or negative (no loss)
    volume_loss > 0 ? volume_loss : nil
  end

  # Reconstruct draft_data hash from normalized tables for API response
  def build_draft_data_from_split(wine_batch_split)
    return {} unless wine_batch_split.is_draft?
    
    split_batches = wine_batch_split.wine_batch_split_batches.includes(:wine_batch_split_vessels, :vessels)
    return {} if split_batches.empty?
    
    split_batch_names = split_batches.map(&:name)
    vessel_map_wine_batches = {}
    allocated_volume_liters = {}
    draft_split_batches = []
    
    split_batches.each do |split_batch|
      # Build vessel map
      split_batch.vessels.each do |vessel|
        vessel_map_wine_batches[vessel.id.to_s] = split_batch.name
      end
      
      # Build allocated volumes
      allocated_volume_liters[split_batch.name] = split_batch.volume_liters.to_f
      
      # Build split batches data
      draft_split_batches << {
        name: split_batch.name,
        vessel_ids: split_batch.vessels.pluck(:id),
        volume_liters: split_batch.volume_liters.to_f
      }
    end
    
    {
      number_of_splites: split_batch_names.length,
      split_batch_names: split_batch_names,
      vessel_map_wine_batches: vessel_map_wine_batches,
      allocated_volume_liters: allocated_volume_liters,
      split_batches_data: draft_split_batches
    }
  end

  # Convert draft to final split by creating wine batches and updating draft records
  def convert_draft_to_split(draft, split_batches_data, service, source_batch, volume_loss = nil)
    ApplicationRecord.transaction do
      # Create a map of batch name to created batch
      created_batches_map = {}
      new_state = split_params[:new_state] || draft.new_state
      split_batches_data.each do |split_data|
        created_batch = service.send(:create_split_batch,
          @team,
          source_batch,
          split_data[:name],
          split_data[:volume_liters].to_d,
          split_data[:vessel_ids] || [],
          draft.split_at || Time.current,
          new_state,
          current_user
        )
        created_batches_map[split_data[:name]] = created_batch
      end
      
      # Update or remove existing draft batches
      existing_batch_names = draft.wine_batch_split_batches.pluck(:name)
      draft.wine_batch_split_batches.each do |split_batch|
        created_batch = created_batches_map[split_batch.name]
        if created_batch
          split_batch.update!(wine_batch_id: created_batch.id)
        else
          # Remove batches that aren't in the final split
          split_batch.destroy!
        end
      end
      
      # Create new wine_batch_split_batches for any batches in split_batches_data that don't exist in draft
      split_batches_data.each do |split_data|
        unless existing_batch_names.include?(split_data[:name])
          created_batch = created_batches_map[split_data[:name]]
          if created_batch
            draft.wine_batch_split_batches.create!(
              wine_batch: created_batch,
              name: split_data[:name],
              volume_liters: split_data[:volume_liters].to_d
            )
          end
        end
      end
      
      # Reload to ensure we have the updated batches
      draft.reload
      
      # Update draft to finalized split
      draft.update!(
        is_draft: false,
        split_at: split_params[:split_at] || draft.split_at,
        new_state: split_params[:new_state] || draft.new_state,
        reason: split_params[:reason] || draft.reason,
        total_volume_liters: split_batches_data.sum { |data| data[:volume_liters].to_d },
        volume_loss: volume_loss || split_params[:volume_loss] || draft.volume_loss
      )
      
      # Assign vessels to batches and update vessel current_wine_batch
      split_batches_data.each do |split_data|
        split_batch = draft.wine_batch_split_batches.find_by(name: split_data[:name])
        created_batch = created_batches_map[split_data[:name]]
        
        if split_batch && created_batch && split_data[:vessel_ids].present?
          split_data[:vessel_ids].each do |vessel_id|
            vessel = @team.vessels.find(vessel_id)
            # Create vessel association if it doesn't exist
            unless split_batch.wine_batch_split_vessels.exists?(vessel_id: vessel_id)
              split_batch.wine_batch_split_vessels.create!(vessel: vessel)
            end
            vessel.update!(current_wine_batch: created_batch)
          end
        end
      end
      
      # Update source batch
      total_split_volume = split_batches_data.sum { |data| data[:volume_liters].to_d }
      total_output_volume = total_split_volume + (draft.volume_loss.to_d || 0)
      remaining_volume = source_batch.current_volume_liters - total_output_volume
      
      new_state = split_params[:new_state] || draft.new_state
      if new_state.present?
        source_batch.update!(
          state: new_state,
          current_volume_liters: [remaining_volume, 0].max
        )
      else
        source_batch.update!(
          current_volume_liters: [remaining_volume, 0].max
        )
      end
      
      @wine_batch_split = draft.reload
    end
  end
end

