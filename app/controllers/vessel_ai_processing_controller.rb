class VesselAiProcessingController < ApplicationController
  before_action :set_team

  def process_input
    begin
      service = VesselAiProcessingService.new(processing_params)
      result = service.process

      if result['error'] || result[:error]
        error_message = result['error'] || result[:error]
        render json: { error: error_message, errors: Array(result['errors'] || result[:errors] || error_message) }, status: :unprocessable_entity
      else
        render json: {
          success: true,
          data: result,
          message: 'Vessel data processed successfully'
        }
      end
    rescue StandardError => e
      Rails.logger.error "Vessel AI Processing Error: #{e.message}"
      render json: { 
        error: 'Failed to process input data',
        details: Rails.env.development? ? e.message : 'Internal server error'
      }, status: :internal_server_error
    end
  end

  def upload_files
    begin
      files = params[:files] || []
      
      if files.empty?
        render json: { error: 'No files provided' }, status: :bad_request
        return
      end

      # Process each file
      processed_files = files.map do |file|
        {
          filename: file.original_filename,
          content_type: file.content_type,
          size: file.size,
          # Store file temporarily for processing
          temp_path: store_temp_file(file)
        }
      end

      # Process files with AI
      service = VesselAiProcessingService.new(
        input_type: 'files',
        input_data: processed_files.to_json
      )
      
      result = service.process

      if result['error'] || result[:error]
        error_message = result['error'] || result[:error]
        render json: { error: error_message, errors: Array(result['errors'] || result[:errors] || error_message) }, status: :unprocessable_entity
      else
        render json: {
          success: true,
          data: result,
          message: 'Files processed successfully'
        }
      end
    rescue StandardError => e
      Rails.logger.error "File Upload Processing Error: #{e.message}"
      render json: { 
        error: 'Failed to process uploaded files',
        details: Rails.env.development? ? e.message : 'Internal server error'
      }, status: :internal_server_error
    ensure
      # Clean up temporary files
      cleanup_temp_files(processed_files) if defined?(processed_files)
    end
  end

  def process_voice
    begin
      voice_data = params[:voice_recording]
      
      if voice_data.blank?
        render json: { error: 'No voice recording provided' }, status: :bad_request
        return
      end

      # Store voice recording temporarily
      voice_url = store_voice_recording(voice_data)
      
      service = VesselAiProcessingService.new(
        input_type: 'voice',
        voice_recording_url: voice_url
      )
      
      result = service.process

      if result['error'] || result[:error]
        error_message = result['error'] || result[:error]
        render json: { error: error_message, errors: Array(result['errors'] || result[:errors] || error_message) }, status: :unprocessable_entity
      else
        render json: {
          success: true,
          data: result,
          message: 'Voice recording processed successfully'
        }
      end
    rescue StandardError => e
      Rails.logger.error "Voice Processing Error: #{e.message}"
      render json: { 
        error: 'Failed to process voice recording',
        details: Rails.env.development? ? e.message : 'Internal server error'
      }, status: :internal_server_error
    ensure
      # Clean up voice recording
      cleanup_voice_recording(voice_url) if defined?(voice_url)
    end
  end

  def process_photo
    begin
      photo_data = params[:photo]
      
      if photo_data.blank?
        render json: { error: 'No photo provided' }, status: :bad_request
        return
      end

      # Store photo temporarily
      photo_url = store_photo(photo_data)
      
      service = VesselAiProcessingService.new(
        input_type: 'photos',
        photo_url: photo_url
      )
      
      result = service.process

      if result['error'] || result[:error]
        error_message = result['error'] || result[:error]
        render json: { error: error_message, errors: Array(result['errors'] || result[:errors] || error_message) }, status: :unprocessable_entity
      else
        render json: {
          success: true,
          data: result,
          message: 'Photo processed successfully'
        }
      end
    rescue StandardError => e
      Rails.logger.error "Photo Processing Error: #{e.message}"
      render json: { 
        error: 'Failed to process photo',
        details: Rails.env.development? ? e.message : 'Internal server error'
      }, status: :internal_server_error
    ensure
      # Clean up photo
      cleanup_photo(photo_url) if defined?(photo_url)
    end
  end

  def process_qr_scan
    begin
      qr_data = params[:qr_data]
      
      if qr_data.blank?
        render json: { error: 'No QR data provided' }, status: :bad_request
        return
      end

      service = VesselAiProcessingService.new(
        input_type: 'qr',
        qr_scan_data: qr_data
      )
      
      result = service.process

      if result['error'] || result[:error]
        error_message = result['error'] || result[:error]
        render json: { error: error_message, errors: Array(result['errors'] || result[:errors] || error_message) }, status: :unprocessable_entity
      else
        render json: {
          success: true,
          data: result,
          message: 'QR scan processed successfully'
        }
      end
    rescue StandardError => e
      Rails.logger.error "QR Processing Error: #{e.message}"
      render json: { 
        error: 'Failed to process QR scan',
        details: Rails.env.development? ? e.message : 'Internal server error'
      }, status: :internal_server_error
    end
  end

  def process_text
    begin
      text_description = params[:text_description]
      
      if text_description.blank?
        render json: { error: 'No text description provided' }, status: :bad_request
        return
      end

      service = VesselAiProcessingService.new(
        input_type: 'text',
        text_description: text_description
      )
      
      result = service.process

      if result['error'] || result[:error]
        error_message = result['error'] || result[:error]
        render json: { error: error_message, errors: Array(result['errors'] || result[:errors] || error_message) }, status: :unprocessable_entity
      else
        render json: {
          success: true,
          data: result,
          message: 'Text description processed successfully'
        }
      end
    rescue StandardError => e
      Rails.logger.error "Text Processing Error: #{e.message}"
      render json: { 
        error: 'Failed to process text description',
        details: Rails.env.development? ? e.message : 'Internal server error'
      }, status: :internal_server_error
    end
  end

  private

  def processing_params
    params.permit(:input_type, :input_data, :voice_recording_url, :photo_url, :qr_scan_data, :text_description)
  end

  def set_team
    @team = current_user.teams.first
    unless @team
      render json: { error: 'No team found for user' }, status: :unprocessable_entity
      return
    end
  end

  def store_temp_file(file)
    temp_dir = Rails.root.join('tmp', 'vessel_processing')
    FileUtils.mkdir_p(temp_dir)
    
    temp_file = Tempfile.new(['vessel_', File.extname(file.original_filename)], temp_dir)
    temp_file.binmode
    temp_file.write(file.read)
    temp_file.rewind
    temp_file.path
  end

  def store_voice_recording(voice_data)
    temp_dir = Rails.root.join('tmp', 'voice_recordings')
    FileUtils.mkdir_p(temp_dir)
    
    temp_file = Tempfile.new(['voice_', '.wav'], temp_dir)
    temp_file.binmode
    temp_file.write(voice_data.read)
    temp_file.rewind
    temp_file.path
  end

  def store_photo(photo_data)
    temp_dir = Rails.root.join('tmp', 'photos')
    FileUtils.mkdir_p(temp_dir)
    
    temp_file = Tempfile.new(['photo_', '.jpg'], temp_dir)
    temp_file.binmode
    temp_file.write(photo_data.read)
    temp_file.rewind
    temp_file.path
  end

  def cleanup_temp_files(processed_files)
    return unless processed_files
    
    processed_files.each do |file|
      File.delete(file[:temp_path]) if File.exist?(file[:temp_path])
    end
  end

  def cleanup_voice_recording(voice_url)
    File.delete(voice_url) if voice_url && File.exist?(voice_url)
  end

  def cleanup_photo(photo_url)
    File.delete(photo_url) if photo_url && File.exist?(photo_url)
  end
end
