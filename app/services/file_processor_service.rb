require 'base64'
require 'fileutils'
require 'stringio'

class FileProcessorService
  class << self
    def process_file(file)
      return nil unless file.present?
      
      case file.content_type
      when 'application/pdf'
        process_pdf(file)
      when /^image\//
        process_image(file)
      else
        Rails.logger.warn("Unsupported file type: #{file.content_type}")
        nil
      end
    end
    
    private
    
    def process_pdf(file)
      # Try text extraction first
      text_result = extract_pdf_text(file)
      return text_result if text_result.present?
      
      # If text extraction fails, try image-based processing
      Rails.logger.info("Text extraction failed, trying image-based PDF processing")
      process_pdf_as_images(file)
    end
    
    def extract_pdf_text(file)
      file.rewind if file.respond_to?(:rewind)
      pdf_content = file.read
      pdf_io = StringIO.new(pdf_content)
      reader = PDF::Reader.new(pdf_io)
      
      extracted_text = ""
      reader.pages.each { |page| extracted_text += page.text + "\n" }
      
      cleaned_text = extracted_text.gsub(/\s+/, ' ').gsub(/\n\s*\n/, "\n\n").strip
      cleaned_text.present? ? cleaned_text : nil
    rescue => e
      Rails.logger.error("PDF text extraction failed: #{e.message}")
      nil
    end
    
    def process_pdf_as_images(file)
      temp_dir = Dir.mktmpdir("pdf_processing_")
      
      begin
        pdf_path = save_pdf_to_temp(file, temp_dir)
        image_files = convert_pdf_to_images(pdf_path, temp_dir)
        
        return nil if image_files.empty?
        
        extracted_text = ""
        image_files.each_with_index do |image_path, index|
          page_text = extract_text_with_claude_vision(image_path)
          if page_text.present?
            extracted_text += "--- Page #{index + 1} ---\n#{page_text}\n\n"
          end
        end
        
        extracted_text.strip.present? ? extracted_text.strip : nil
      rescue => e
        Rails.logger.error("PDF image processing failed: #{e.message}")
        nil
      ensure
        FileUtils.rm_rf(temp_dir) if Dir.exist?(temp_dir)
      end
    end
    
    def process_image(file)
      # Convert HEIC/HEIF to JPEG if needed
      converted_file = convert_image_if_needed(file)
      
      # Return the converted file for further processing
      converted_file
    end
    
    def convert_image_if_needed(file)
      convertible_formats = %w[image/heic image/heif]
      
      return file unless convertible_formats.include?(file.content_type)
      
      temp_file = Tempfile.new(['converted_image', '.jpg'])
      
      ImageProcessing::MiniMagick
        .source(file)
        .convert('jpg')
        .quality(85)
        .call(destination: temp_file.path)
      
      ActionDispatch::Http::UploadedFile.new(
        tempfile: temp_file,
        filename: "#{File.basename(file.original_filename, '.*')}.jpg",
        type: 'image/jpeg',
        head: "Content-Disposition: form-data; name=\"image\"; filename=\"#{File.basename(file.original_filename, '.*')}.jpg\"\r\nContent-Type: image/jpeg\r\n"
      )
    rescue => e
      Rails.logger.error("Image conversion failed: #{e.message}")
      raise StandardError, "Failed to convert image to JPEG. Please try converting the image manually or use a different format."
    end
    
    def save_pdf_to_temp(pdf_file, temp_dir)
      pdf_file.rewind if pdf_file.respond_to?(:rewind)
      pdf_content = pdf_file.read
      pdf_path = File.join(temp_dir, "input.pdf")
      File.binwrite(pdf_path, pdf_content)
      pdf_path
    end
    
    def convert_pdf_to_images(pdf_path, temp_dir)
      begin
        output_prefix = File.join(temp_dir, "page")
        
        # Use MiniMagick to convert PDF to JPEG images
        ImageProcessing::MiniMagick
          .source(pdf_path)
          .convert('jpeg')
          .quality(85)
          .call(destination: "#{output_prefix}-%03d.jpg")
        
        # Find all generated image files
        image_files = Dir.glob("#{output_prefix}-*.jpg").sort
        Rails.logger.info("Converted PDF to #{image_files.count} images")
        image_files
      rescue => e
        Rails.logger.error("PDF to image conversion failed: #{e.message}")
        []
      end
    end
    
    def extract_text_with_claude_vision(image_path)
      begin
        image_data = File.binread(image_path)
        base64_image = Base64.strict_encode64(image_data)
        
        client = Anthropic::Client.new(access_token: Rails.application.config.anthropic_api_keys[:chat])
        
        response = client.messages(
          parameters: {
            model: AnthropicLlmService::CONVERSATION_MODEL,
            max_tokens: AnthropicLlmService::MAX_TOKENS,
            messages: [{
              role: 'user',
              content: [
                {
                  type: 'image',
                  source: {
                    type: 'base64',
                    media_type: 'image/jpeg',
                    data: base64_image
                  }
                },
                {
                  type: 'text',
                  text: "Extract all text content from this document page. Return only the extracted text."
                }
              ]
            }]
          }
        )
        
        response["content"].first["text"]
      rescue => e
        Rails.logger.error("Claude Vision API failed: #{e.message}")
        nil
      end
    end
  end
end
