# frozen_string_literal: true

class BlendingDraftsController < ApplicationController
  before_action :set_team
  before_action :set_blending_draft, only: [:show, :update, :submit, :calculate_source_vessel_amounts, :calculate_destination_vessel_amounts]
  before_action :authorize_team_member
  before_action :authorize_team_admin, only: [:submit]

  def index
    @blending_drafts = @team.blending_drafts.drafts
      .includes(:user, :wine_profile, :source_wine_batches)
      .order(updated_at: :desc)
    @blending_drafts = paginate(@blending_drafts)

    render :index
  end

  def show
    render :show
  end

  def find_by_source_batches
    # Get source_batch_ids from query params
    source_batch_ids = params[:source_batch_ids] || params["source_batch_ids"]
    
    if source_batch_ids.blank?
      return render json: { errors: ["source_batch_ids parameter is required"] }, status: :bad_request
    end

    # Handle comma-separated string format
    if source_batch_ids.is_a?(String) && source_batch_ids.include?(",")
      source_batch_ids = source_batch_ids.split(",").map(&:strip).reject(&:blank?)
    end

    source_batch_ids = Array(source_batch_ids).map(&:to_i).reject(&:zero?).sort
    
    if source_batch_ids.empty?
      return render json: { errors: ["source_batch_ids must contain at least one valid batch ID"] }, status: :bad_request
    end
    
    # Find existing draft with same source batch combination
    @blending_draft = find_existing_draft_by_source_batches(source_batch_ids)
    
    if @blending_draft
      render :show
    else
      render json: { errors: ["No draft found with the provided source_batch_ids"] }, status: :not_found
    end
  end

  def save_as_draft
    # Save progress at any step - can be called from any step
    # Support both old format (blendingFormData) and new format (direct params)
    blending_form_data = params[:blendingFormData] || params

    # Extract source batch IDs to check for existing draft
    source_batch_ids = blending_form_data[:source_batch_ids] || blending_form_data["source_batch_ids"]
    source_batch_ids = Array(source_batch_ids).map(&:to_i).sort if source_batch_ids.present?

    is_new_draft = false
    ActiveRecord::Base.transaction do
      # Find existing draft with same source batch combination
      existing_draft = find_existing_draft_by_source_batches(source_batch_ids) if source_batch_ids.present?

      if existing_draft
        @blending_draft = existing_draft
      else
        # Create new draft if none exists
        @blending_draft = @team.blending_drafts.create!(
          user: current_user,
          current_step: 1,
          is_draft: true
        )
        is_new_draft = true
      end

      # Map frontend field names to backend field names
      update_params = {
        new_blend_name: blending_form_data[:blend_name] || blending_form_data["blend_name"] || blending_form_data[:new_blend_name] || blending_form_data["new_blend_name"],
        new_blend_vintage: blending_form_data[:blend_vintage] || blending_form_data["blend_vintage"] || blending_form_data[:new_blend_vintage] || blending_form_data["new_blend_vintage"],
        wine_profile_id: blending_form_data[:wine_profile_id] || blending_form_data["wine_profile_id"],
        blend_date_time: parse_datetime(blending_form_data[:blend_date_time] || blending_form_data["blend_date_time"]),
        new_state: blending_form_data[:blend_state] || blending_form_data["blend_state"] || blending_form_data[:new_state] || blending_form_data["new_state"],
        notes: blending_form_data[:notes] || blending_form_data["notes"],
        target_volume_liters: blending_form_data[:target_volume_liters] || blending_form_data["target_volume_liters"],
        current_step: blending_form_data[:current_step] || blending_form_data["current_step"] || @blending_draft.current_step,
        is_draft: true
      }.compact

      @blending_draft.update!(update_params)

      # Update source batches (Step 1)
      if source_batch_ids.present?
        @blending_draft.blending_draft_source_batches.destroy_all
        source_batch_ids.each do |batch_id|
          batch = @team.wine_batches.find_by(id: batch_id)
          @blending_draft.blending_draft_source_batches.create!(wine_batch: batch) if batch
        end
      end

      # Update trial options (Step 2)
      # Support both old format (trial_options array) and new format (trial_blend_options array)
      trial_options_data = blending_form_data[:trial_blend_options] || blending_form_data["trial_blend_options"] || blending_form_data[:trial_options] || blending_form_data["trial_options"]
      selected_option_id = blending_form_data[:selected_final_blend_option_id] || blending_form_data["selected_final_blend_option_id"]

      if trial_options_data.present?
        @blending_draft.trial_options.destroy_all

        Array(trial_options_data).each_with_index do |option_data, index|
          # Convert ActionController::Parameters to Hash if needed
          # Use to_unsafe_h to properly convert nested ActionController::Parameters
          if option_data.is_a?(ActionController::Parameters)
            option_data = option_data.to_unsafe_h
          end        
          # Handle new format: option has id, percentages as object with batch_id keys
          # Handle old format: option has option_number, percentages as array
          option_number = (index + 1)
          option_id = option_data[:id] || option_data["id"]
          notes = option_data[:notes] || option_data["notes"] || ""
          
          # Determine if this option is selected
          is_selected = if selected_option_id.present?
            (option_id == selected_option_id || option_id.to_s == selected_option_id.to_s)
          else
            option_data[:selected_option] || option_data["selected_option"] || false
          end

          option = @blending_draft.trial_options.create!(
            option_number: option_number,
            notes: notes,
            selected_option: is_selected
          )

          # Handle percentages - new format has percentages as object { "24": 50, "26": 50 }
          # Old format has percentages as array [{ wine_batch_id: 24, percentage: 50 }]
          percentages_data = option_data[:percentages] || option_data["percentages"]
          
          # Handle JSON string format
          if percentages_data.is_a?(String)
            begin
              percentages_data = JSON.parse(percentages_data)
            rescue JSON::ParserError
              Rails.logger.warn "Failed to parse percentages_data as JSON: #{percentages_data}"
              percentages_data = nil
            end
          end
          
          # Convert ActionController::Parameters to Hash if needed
          # Use to_unsafe_h to properly convert nested ActionController::Parameters
          if percentages_data.is_a?(ActionController::Parameters)
            percentages_data = percentages_data.to_unsafe_h
          end
          
          if percentages_data.present?
            if percentages_data.is_a?(Hash)
              # New format: percentages is an object with batch_id as keys
              percentages_data.each do |batch_id_str, percentage|
                batch_id = batch_id_str.to_i
                next if batch_id.zero?
                
                batch = @team.wine_batches.find_by(id: batch_id)
                if batch
                  option.trial_percentages.create!(
                    wine_batch: batch,
                    percentage: percentage.to_f
                  )
                else
                  Rails.logger.warn "Wine batch with id #{batch_id} not found for trial option #{option.id}"
                end
              end
            elsif percentages_data.is_a?(Array)
              # Old format: percentages is an array
              Array(percentages_data).each do |perc_data|
                # Convert to hash if it's ActionController::Parameters
                # Use to_unsafe_h to properly convert nested ActionController::Parameters
                perc_data = perc_data.to_unsafe_h if perc_data.is_a?(ActionController::Parameters)
                
                batch_id = perc_data[:wine_batch_id] || perc_data["wine_batch_id"]
                percentage = perc_data[:percentage] || perc_data["percentage"]
                
                next if batch_id.blank? || percentage.blank?
                
                batch_id = batch_id.to_i
                next if batch_id.zero?
                
                batch = @team.wine_batches.find_by(id: batch_id)
                if batch
                  option.trial_percentages.create!(
                    wine_batch: batch,
                    percentage: percentage.to_f
                  )
                else
                  Rails.logger.warn "Wine batch with id #{batch_id} not found for trial option #{option.id}"
                end
              end
            else
              Rails.logger.warn "Unexpected percentages_data format: #{percentages_data.class} - #{percentages_data.inspect}"
            end
          end
        end
      end

      # Update source vessels (Step 3)
      # Support both old format (source_vessel_ids) and new format (source_vessel_selections + source_vessel_blend_amounts)
      source_vessel_selections = blending_form_data[:source_vessel_selections] || blending_form_data["source_vessel_selections"]
      source_vessel_ids_old = blending_form_data[:source_vessel_ids] || blending_form_data["source_vessel_ids"]
      source_vessel_blend_amounts = blending_form_data[:source_vessel_blend_amounts] || blending_form_data["source_vessel_blend_amounts"] || {}

      vessel_ids = source_vessel_selections || source_vessel_ids_old
      if vessel_ids.present?
        vessel_ids = Array(vessel_ids).map(&:to_i)
        @blending_draft.source_vessels.destroy_all
        vessel_ids.each do |vessel_id|
          vessel = @team.vessels.find_by(id: vessel_id)
          if vessel
            # Use provided blend amount or default to vessel utilization
            blend_amount = if source_vessel_blend_amounts.present? && source_vessel_blend_amounts[vessel_id.to_s]
              source_vessel_blend_amounts[vessel_id.to_s].to_f
            elsif source_vessel_blend_amounts.present? && source_vessel_blend_amounts[vessel_id.to_i]
              source_vessel_blend_amounts[vessel_id.to_i].to_f
            else
              vessel.utilized_quantity_liters || 0
            end
            @blending_draft.source_vessels.create!(vessel: vessel, blend_amount_liters: blend_amount)
          end
        end
      end

      # Update destination vessels (Step 3)
      # Support both old format (destination_vessel_ids) and new format (destination_vessel_selections + destination_vessel_blend_amounts)
      destination_vessel_selections = blending_form_data[:destination_vessel_selections] || blending_form_data["destination_vessel_selections"]
      destination_vessel_ids_old = blending_form_data[:destination_vessel_ids] || blending_form_data["destination_vessel_ids"]
      destination_vessel_blend_amounts = blending_form_data[:destination_vessel_blend_amounts] || blending_form_data["destination_vessel_blend_amounts"] || {}

      dest_vessel_ids = destination_vessel_selections || destination_vessel_ids_old
      if dest_vessel_ids.present?
        dest_vessel_ids = Array(dest_vessel_ids).map(&:to_i)
        @blending_draft.destination_vessels.destroy_all
        dest_vessel_ids.each do |vessel_id|
          vessel = @team.vessels.find_by(id: vessel_id)
          if vessel
            # Use provided blend amount or default to 0
            blend_amount = if destination_vessel_blend_amounts.present? && destination_vessel_blend_amounts[vessel_id.to_s]
              destination_vessel_blend_amounts[vessel_id.to_s].to_f
            elsif destination_vessel_blend_amounts.present? && destination_vessel_blend_amounts[vessel_id.to_i]
              destination_vessel_blend_amounts[vessel_id.to_i].to_f
            else
              0
            end
            @blending_draft.destination_vessels.create!(vessel: vessel, blend_amount_liters: blend_amount)
          end
        end
      end

      # Handle attached files (Step 2)
      # Destroy all existing attachments first, then save new ones
      @blending_draft.attachments.destroy_all
      
      attached_files = blending_form_data[:attached_files] || blending_form_data["attached_files"] || []
      if attached_files.present?
        # Since we destroyed all attachments, treat all as "create" actions
        attached_files = Array(attached_files).map do |attachment_data|
          attachment_data = attachment_data.with_indifferent_access if attachment_data.is_a?(Hash)
          attachment_data[:action] = "create"
          attachment_data["action"] = "create"
          attachment_data
        end
        
        attachment_result = handle_attachments(attached_files)
        if attachment_result && attachment_result[:errors]
          # Create a temporary record to raise validation errors
          temp_record = @blending_draft.class.new
          attachment_result[:errors].each { |error| temp_record.errors.add(:base, error) }
          raise ActiveRecord::RecordInvalid.new(temp_record)
        end
      end
    end

    render :show, status: is_new_draft ? :created : :ok
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def update
    @blending_draft.update!(blending_draft_params)
    render :show
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def submit
    # Finalize the blend
    # Handle any attachments before finalizing
    attached_files = params[:attached_files] || params["attached_files"] || []
    if attached_files.present?
      attachment_result = handle_attachments(attached_files)
      if attachment_result && attachment_result[:errors]
        return render json: { errors: attachment_result[:errors] }, status: attachment_result[:status] || :unprocessable_entity
      end
    end

    service = BlendingDraftService.new
    result = service.finalize_blend(@blending_draft, current_user)
    
    render json: {
      blending_event: result.blending_event,
      wine_batch: result.wine_batch,
      message: "Blend created successfully"
    }, status: :created
  rescue ArgumentError => e
    render json: { errors: [e.message] }, status: :unprocessable_entity
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def calculate_source_vessel_amounts
    # Calculate blend amounts for source vessels based on sequential fill
    selected_option = @blending_draft.selected_trial_option
    unless selected_option
      return render json: { errors: ["No trial option selected"] }, status: :bad_request
    end

    target_volume = @blending_draft.target_volume_liters
    unless target_volume.present? && target_volume > 0
      return render json: { errors: ["Target volume is required"] }, status: :bad_request
    end

    service = BlendingDraftService.new
    amounts = service.calculate_source_vessel_amounts(@blending_draft, selected_option, target_volume)

    # Update draft source vessels with calculated amounts
    amounts.each do |vessel_data|
      source_vessel = @blending_draft.source_vessels.find_by(vessel_id: vessel_data[:vessel_id])
      if source_vessel
        source_vessel.update!(blend_amount_liters: vessel_data[:blend_amount_liters])
      else
        @blending_draft.source_vessels.create!(
          vessel_id: vessel_data[:vessel_id],
          blend_amount_liters: vessel_data[:blend_amount_liters]
        )
      end
    end

    render json: {
      source_vessel_amounts: amounts,
      message: "Source vessel amounts calculated successfully"
    }
  rescue ArgumentError => e
    render json: { errors: [e.message] }, status: :unprocessable_entity
  end

  def calculate_destination_vessel_amounts
    # Calculate blend amounts for destination vessels using sequential fill
    target_volume = @blending_draft.target_volume_liters
    unless target_volume.present? && target_volume > 0
      return render json: { errors: ["Target volume is required"] }, status: :bad_request
    end

    service = BlendingDraftService.new
    amounts = service.calculate_destination_vessel_amounts(@blending_draft, target_volume)

    # Update draft destination vessels with calculated amounts
    amounts.each do |vessel_data|
      dest_vessel = @blending_draft.destination_vessels.find_by(vessel_id: vessel_data[:vessel_id])
      if dest_vessel
        dest_vessel.update!(blend_amount_liters: vessel_data[:blend_amount_liters])
      else
        @blending_draft.destination_vessels.create!(
          vessel_id: vessel_data[:vessel_id],
          blend_amount_liters: vessel_data[:blend_amount_liters]
        )
      end
    end

    render json: {
      destination_vessel_amounts: amounts,
      message: "Destination vessel amounts calculated successfully"
    }
  rescue ArgumentError => e
    render json: { errors: [e.message] }, status: :unprocessable_entity
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_blending_draft
    @blending_draft = @team.blending_drafts.find(params[:id])
  end

  def blending_draft_params
    params.require(:blending_draft).permit(
      :new_blend_name,
      :new_blend_vintage,
      :wine_profile_id,
      :blend_date_time,
      :new_state,
      :notes,
      :target_volume_liters,
      :current_step,
      source_batch_ids: [],
      trial_options: [
        :option_number,
        :notes,
        :selected_option,
        percentages: [:wine_batch_id, :percentage]
      ],
      source_vessel_ids: [],
      destination_vessel_ids: []
    )
  end

  def parse_datetime(datetime_string)
    return nil if datetime_string.blank?
    parse_time_in_team_timezone(datetime_string, @team)
  end

  def find_existing_draft_by_source_batches(source_batch_ids)
    return nil if source_batch_ids.blank?

    # Get all draft blending drafts for this team
    drafts = @team.blending_drafts.includes(:trial_options, trial_options: :trial_percentages)

    # Find draft with matching source batch combination
    drafts.find do |draft|
      draft_batch_ids = draft.blending_draft_source_batches.pluck(:wine_batch_id).sort
      draft_batch_ids == source_batch_ids
    end
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end

  def handle_attachments(attachments_params)
    return nil if attachments_params.blank?

    Array(attachments_params).each do |attachment_data|
      # Convert string keys to symbol keys for consistency
      attachment_data = attachment_data.with_indifferent_access if attachment_data.is_a?(Hash)
      
      action = attachment_data[:action] || attachment_data["action"] || "create"
      
      case action
      when "create"
        # Extract file metadata from the provided data
        file_url = attachment_data[:file_url] || attachment_data["file_url"]
        original_filename = attachment_data[:original_filename] || attachment_data["original_filename"]
        file_size = attachment_data[:file_size] || attachment_data["file_size"]
        content_type = attachment_data[:content_type] || attachment_data["content_type"]
        file_type = attachment_data[:file_type] || attachment_data["file_type"]
        caption = attachment_data[:caption] || attachment_data["caption"]

        # Validate required fields
        unless file_url.present? && file_type.present?
          Rails.logger.error "Missing required fields: file_url and file_type are required"
          next
        end

        attachment = @blending_draft.attachments.build(
          file_type: file_type,
          caption: caption,
          version: 1,
          file_url: file_url,
          original_filename: original_filename,
          file_size: file_size,
          content_type: content_type
        )

        attachment.save!

      when "update"
        attachment = @blending_draft.attachments.find_by(id: attachment_data[:id] || attachment_data["id"])
        if attachment
          update_params = {}
          update_params[:caption] = attachment_data[:caption] || attachment_data["caption"] if attachment_data[:caption].present? || attachment_data["caption"].present?
          
          attachment.update!(update_params) if update_params.present?
        else
          Rails.logger.warn "Attachment with id #{attachment_data[:id] || attachment_data["id"]} not found for update"
        end

      when "replace"
        attachment = @blending_draft.attachments.find_by(id: attachment_data[:id] || attachment_data["id"])
        if attachment
          file_url = attachment_data[:file_url] || attachment_data["file_url"]
          original_filename = attachment_data[:original_filename] || attachment_data["original_filename"]
          file_size = attachment_data[:file_size] || attachment_data["file_size"]
          content_type = attachment_data[:content_type] || attachment_data["content_type"]

          unless file_url.present?
            Rails.logger.error "Missing required field: file_url is required for replace"
            next
          end

          attachment.update!(
            version: attachment.version + 1,
            file_url: file_url,
            original_filename: original_filename,
            file_size: file_size,
            content_type: content_type
          )
        else
          Rails.logger.warn "Attachment with id #{attachment_data[:id] || attachment_data["id"]} not found for replace"
        end

      when "delete"
        attachment = @blending_draft.attachments.find_by(id: attachment_data[:id] || attachment_data["id"])
        if attachment
          attachment.destroy!
        else
          Rails.logger.warn "Attachment with id #{attachment_data[:id] || attachment_data["id"]} not found for deletion"
        end
      end
    end

    nil
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error "Attachment handling error: #{e.record.errors.full_messages.join(', ')}"
    {
      errors: e.record.errors.full_messages,
      status: :unprocessable_entity
    }
  rescue => e
    Rails.logger.error "Attachment handling error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")
    {
      errors: ["Failed to process attachments: #{e.message}"],
      status: :unprocessable_entity
    }
  end

  def get_extension_from_content_type(content_type)
    case content_type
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
  end

  def detect_content_type_from_file_type(file_type)
    case file_type.to_s
    when "photo"
      "image/jpeg" # Default to JPEG for photos
    when "document"
      "application/pdf" # Default to PDF for documents
    else
      "application/octet-stream"
    end
  end
end

