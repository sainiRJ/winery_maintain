class ChatMessages::UserMessage < ChatMessage
  attr_accessor :images

  validates :content,
  presence: true, unless: :has_images?

  def initialize(attributes = {})
    # Extract images attribute to prevent it from being passed to the database
    image_attr = attributes.delete(:image)
    images_attr = attributes.delete(:images)
    
    if image_attr.present?
      self.images = [image_attr]
    elsif images_attr.present?
      self.images = images_attr.is_a?(Array) ? images_attr : [images_attr]
    else
      self.images = []
    end
    
    super(attributes)
  end

  def has_images?
    images.present? && images.any? { |img| img.present? }
  end

  def to_llm_format
    message_content = []
    pdf_content_parts = []

    if images.present?
      images.each do |file|
        next unless file.present?
        
        if file.content_type == 'application/pdf'
          # Use unified file processor for PDFs
          extracted_text = FileProcessorService.process_file(file)
          if extracted_text.present?
            pdf_content_parts << {
              filename: file.original_filename,
              content: extracted_text
            }
          end
        else
          # Use unified file processor for images
          processed_file = FileProcessorService.process_file(file)
          processed_file.rewind if processed_file.respond_to?(:rewind)
          image_data = Base64.strict_encode64(processed_file.read)
          message_content << {
            type: "image",
            source: {
              type: "base64",
              media_type: processed_file.content_type,
              data: image_data
            }
          }
        end
      end
    end

    text_content = content.present? ? content : ""
    
    if pdf_content_parts.any?
      pdf_section = "\n\n📄 **PDF Content Analysis:**\n"
      pdf_content_parts.each do |pdf_part|
        pdf_section += "\n**File: #{pdf_part[:filename]}**\n"
        pdf_section += "**Extracted Text Content:**\n```\n#{pdf_part[:content]}\n```\n"
        pdf_section += "\n**IMPORTANT: The user uploaded a PDF file and wants you to analyze its content. The text above was successfully extracted from the PDF using Claude Vision. Please analyze this content and respond to the user's request about the PDF. Do NOT say you cannot read PDFs - you have the content right here!**\n"
      end
      text_content += pdf_section
    end

    if text_content.present?
      message_content << { type: "text", text: text_content }
    end

    message_content.any? ? [{ role: "user", content: message_content }] : []
  end

  def save(*args)
    self.has_image = has_images?
    super(*args)
  end
end
