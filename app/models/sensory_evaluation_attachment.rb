class SensoryEvaluationAttachment < ApplicationRecord
  belongs_to :sensory_evaluation
  has_one_attached :file

  enum :file_type, { photo: "photo", document: "document" }

  validates :file_type, presence: true, inclusion: { in: file_types.keys }
  validates :caption, length: { maximum: 200 }, if: -> { file_type == "photo" }
  validates :version, presence: true, numericality: { greater_than: 0 }
  validates :file, presence: true, on: :update

  # File type validations
  validate :validate_photo_file_type, if: -> { file_type == "photo" && file.attached? }
  validate :validate_document_file_type, if: -> { file_type == "document" && file.attached? }
  validate :validate_file_size, if: -> { file.attached? }

  # Business rule validations
  validate :validate_photo_limit, if: -> { file_type == "photo" }
  validate :validate_document_limit, if: -> { file_type == "document" }

  # Access ActiveStorage data
  def original_filename
    file.filename.to_s if file.attached?
  end

  def file_size
    file.byte_size if file.attached?
  end

  def content_type
    file.content_type if file.attached?
  end

  def uploaded_by
    sensory_evaluation.user
  end

  def file_url
    return nil unless file.attached?

    # Force set URL options if not set
    if ActiveStorage::Current.url_options.blank?
      ActiveStorage::Current.url_options = Rails.application.config.active_storage.default_url_options
    end

    file.url(expires_in: 1.hour)
  rescue => e
    Rails.logger.error "Error generating file URL: #{e.message}"
    nil
  end

  def thumbnail_url
    return file_url unless file_type == "photo" && file.attached?

    if ActiveStorage::Current.url_options.blank?
      ActiveStorage::Current.url_options = Rails.application.config.active_storage.default_url_options
    end

    file.representation(resize_to_limit: [ 300, 300 ]).url(expires_in: 1.hour)
  rescue => e
    Rails.logger.error "Error generating thumbnail URL: #{e.message}"
    file_url
  end

  def url_expires_at
    1.hour.from_now if file.attached?
  end

  def as_json(options = {})
    super(options).merge({
      file_url: file_url,
      thumbnail_url: thumbnail_url,
      expires_at: url_expires_at,
      original_filename: original_filename,
      file_size: file_size,
      content_type: content_type
    })
  end

  private

  def validate_photo_file_type
    allowed_types = [ "image/jpeg", "image/png", "image/heic" ]
    unless allowed_types.include?(file.content_type)
      errors.add(:file, "must be JPEG, PNG, or HEIC format")
    end
  end

  def validate_document_file_type
    allowed_types = [
      "application/pdf",
      "application/msword",
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
      "application/vnd.ms-excel",
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      "text/plain",
      "text/csv"
    ]
    unless allowed_types.include?(file.content_type)
      errors.add(:file, "must be PDF, DOC, DOCX, XLS, XLSX, TXT, or CSV format")
    end
  end

  def validate_file_size
    max_size = file_type == "photo" ? 10.megabytes : 25.megabytes
    if file.byte_size > max_size
      errors.add(:file, "must be less than #{max_size / 1.megabyte}MB")
    end
  end

  def validate_photo_limit
    existing_photos = sensory_evaluation.sensory_evaluation_attachments.where(file_type: "photo").count
    if persisted?
      existing_photos -= 1 # Exclude current record if updating
    end
    if existing_photos >= 10
      errors.add(:base, "Maximum 10 photos allowed per sensory evaluation")
    end
  end

  def validate_document_limit
    existing_documents = sensory_evaluation.sensory_evaluation_attachments.where(file_type: "document").count
    if persisted?
      existing_documents -= 1 # Exclude current record if updating
    end
    if existing_documents >= 5
      errors.add(:base, "Maximum 5 documents allowed per sensory evaluation")
    end
  end
end
