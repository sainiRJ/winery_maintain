class FileUploadsController < ApplicationController
  before_action :set_team
  before_action :authorize_team_member

  def create
    unless params[:file].present?
      return render json: { error: "No file provided" }, status: :bad_request
    end

    file = params[:file]
    file_type = params[:file_type] || "document"

    # Validate file type
    unless %w[photo document].include?(file_type)
      return render json: { error: "Invalid file type. Must be 'photo' or 'document'" }, status: :bad_request
    end

    # Validate file size before processing
    max_size = file_type == "photo" ? 10.megabytes : 25.megabytes
    if file.size > max_size
      return render json: { error: "File too large. Maximum size is #{max_size / 1.megabyte}MB" }, status: :unprocessable_entity
    end

    # Validate content type
    content_type = file.content_type

    # Define allowed types for each category
    photo_types = [ "image/jpeg", "image/png", "image/heic" ]
    document_types = [
      "application/pdf",
      "application/msword",
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
      "application/vnd.ms-excel",
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      "text/plain",
      "text/csv"
    ]

    # Check if content type is valid for the specified file_type
    if file_type == "photo"
      unless photo_types.include?(content_type)
        return render json: { error: "Invalid photo format. Must be JPEG, PNG, or HEIC" }, status: :unprocessable_entity
      end
    elsif file_type == "document"
      unless document_types.include?(content_type)
        return render json: { error: "Invalid document format. Must be PDF, DOC, DOCX, XLS, XLSX, TXT, or CSV" }, status: :unprocessable_entity
      end
    end

    # Create a blob directly using Active Storage (this uploads to Azure)
    # No need for a temporary model
    # Ensure we're using the correct storage service (Azure in production)
    ActiveStorage::Current.url_options = Rails.application.config.active_storage.default_url_options if Rails.application.config.active_storage.default_url_options.present?

    blob = ActiveStorage::Blob.create_and_upload!(
      io: file.open,
      filename: file.original_filename,
      content_type: file.content_type
    )

    if blob.persisted?
      # Generate URL based on current storage service
      file_url = if Rails.application.config.active_storage.service == :azure
        blob.url(expires_in: 1.hour)
      else
        # For local development, use the blob's URL with proper options
        blob.url
      end

      render json: {
        success: true,
        file_url: file_url,
        original_filename: file.original_filename,
        file_size: file.size,
        content_type: content_type,
        file_type: file_type,
        blob_key: blob.key
      }, status: :created
    else
      render json: { error: "Failed to upload file to storage" }, status: :internal_server_error
    end

  rescue => e
    Rails.logger.error "File upload error: #{e.message}"
    render json: { error: "File upload failed: #{e.message}" }, status: :internal_server_error
  end

  def destroy
    blob_key = params[:blob_key]

    unless blob_key.present?
      return render json: { error: "No blob key provided" }, status: :bad_request
    end

    # Find the blob by key
    blob = ActiveStorage::Blob.find_by(key: blob_key)

    unless blob
      return render json: { error: "File not found" }, status: :not_found
    end

    # Delete the blob (this will also delete from Azure)
    if blob.destroy
      render json: { success: true, message: "File deleted successfully" }, status: :ok
    else
      render json: { error: "Failed to delete file" }, status: :internal_server_error
    end

  rescue => e
    Rails.logger.error "File deletion error: #{e.message}"
    render json: { error: "File deletion failed: #{e.message}" }, status: :internal_server_error
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def authorize_team_member
    head :forbidden unless current_user.member_of?(@team)
  end
end
