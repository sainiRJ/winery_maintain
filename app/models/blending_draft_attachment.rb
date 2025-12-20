# frozen_string_literal: true

# The BlendingDraftAttachment model handles file attachments for blending drafts.
#
# This model supports attaching documents (PDF, DOC, DOCX, XLS, XLSX, TXT, CSV)
# and photos (JPEG, PNG, HEIC) to blending drafts, typically in Step 2 (Trial Blends).
#
# Key Associations:
# - BlendingDraft: The draft this attachment belongs to
# - ActiveStorage: File storage via has_one_attached :file
#
# Key Constraints:
# - Maximum 10 photos per draft
# - Maximum 5 documents per draft
# - Photo size limit: 10MB
# - Document size limit: 25MB
class BlendingDraftAttachment < ApplicationRecord
  belongs_to :blending_draft
  has_one_attached :file

  enum :file_type, { photo: "photo", document: "document" }

  validates :file_type, presence: true, inclusion: { in: file_types.keys }
  validates :caption, length: { maximum: 200 }, if: -> { file_type == "photo" }
  validates :version, presence: true, numericality: { greater_than: 0 }
  # Validate that either file_url or file is present
  validate :file_or_file_url_present

  # File type validations
  validate :validate_photo_file_type, if: -> { file_type == "photo" && file.attached? }
  validate :validate_document_file_type, if: -> { file_type == "document" && file.attached? }
  validate :validate_file_size, if: -> { file.attached? }

  # Business rule validations
  validate :validate_photo_limit, if: -> { file_type == "photo" }
  validate :validate_document_limit, if: -> { file_type == "document" }

  # Access file data - prefer column values over ActiveStorage
  def original_filename
    return read_attribute(:original_filename) if read_attribute(:original_filename).present?
    file.filename.to_s if file.attached?
  end

  def file_size
    return read_attribute(:file_size) if read_attribute(:file_size).present?
    file.byte_size if file.attached?
  end

  def content_type
    return read_attribute(:content_type) if read_attribute(:content_type).present?
    file.content_type if file.attached?
  end

  def uploaded_by
    blending_draft.user
  end

  def file_url
    # Prefer stored file_url column over ActiveStorage
    stored_url = read_attribute(:file_url)
    return stored_url if stored_url.present?
    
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

  private

  def file_or_file_url_present
    # Check if file_url column exists and has a value, or if file is attached
    file_url_present = if has_attribute?(:file_url)
      read_attribute(:file_url).present?
    else
      false
    end
    
    if !file_url_present && !file.attached?
      errors.add(:base, "Either file_url or file must be present")
    end
  end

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
    existing_photos = blending_draft.attachments.where(file_type: "photo").count
    if persisted?
      existing_photos -= 1 # Exclude current record if updating
    end
    if existing_photos >= 10
      errors.add(:base, "Maximum 10 photos allowed per blending draft")
    end
  end

  def validate_document_limit
    existing_documents = blending_draft.attachments.where(file_type: "document").count
    if persisted?
      existing_documents -= 1 # Exclude current record if updating
    end
    if existing_documents >= 5
      errors.add(:base, "Maximum 5 documents allowed per blending draft")
    end
  end
end



