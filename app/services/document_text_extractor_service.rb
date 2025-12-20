class DocumentTextExtractorService
  # Service to extract text from documents and chunk them for LLM consumption
  # Supports PDF, DOC, DOCX, XLS, XLSX, TXT, CSV formats

  def initialize(attachment)
    @attachment = attachment
    @file = attachment.file
  end

  # Extract text content from document and return chunks
  # @param max_chunk_size [Integer] Maximum tokens per chunk (default: 4000)
  # @return [Array<String>] Array of text chunks
  def extract_text_chunks(max_chunk_size: 4000)
    return [] unless @file.attached?

    begin
      raw_text = extract_raw_text
      return [] if raw_text.blank?

      # Simple chunking by character count (rough approximation of tokens)
      chunk_size = max_chunk_size * 4 # Rough conversion from tokens to characters
      chunks = []

      raw_text.scan(/.{1,#{chunk_size}}/m).each_with_index do |chunk, index|
        next if chunk.strip.blank?

        # Add document metadata to each chunk
        chunk_with_metadata = format_chunk_with_metadata(chunk, index + 1)
        chunks << chunk_with_metadata
      end

      # Limit total chunks to prevent overwhelming the LLM
      chunks.first(5)
    rescue => e
      Rails.logger.error "Error extracting text from document #{@attachment.id}: #{e.message}"
      [ "[Error extracting document content: #{e.message}]" ]
    end
  end

  private

  def extract_raw_text
    case @file.content_type
    when "application/pdf"
      extract_pdf_text
    when "application/msword"
      extract_doc_text
    when "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
      extract_docx_text
    when "application/vnd.ms-excel"
      extract_xls_text
    when "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
      extract_xlsx_text
    when "text/plain"
      extract_txt_text
    when "text/csv"
      extract_csv_text
    else
      Rails.logger.warn "Unsupported content type: #{@file.content_type}"
      nil
    end
  end

  def extract_pdf_text
    require "pdf-reader"

    content = ""
    @file.open do |file|
      reader = PDF::Reader.new(file)
      reader.pages.each do |page|
        content += page.text + "\n"
      end
    end
    content
  rescue => e
    Rails.logger.error "Error extracting PDF text: #{e.message}"
    nil
  end

  def extract_doc_text
    require "docx"

    content = ""
    @file.open do |file|
      doc = Docx::Document.open(file.path)
      doc.paragraphs.each do |paragraph|
        content += paragraph.text + "\n"
      end
    end
    content
  rescue => e
    Rails.logger.error "Error extracting DOC text: #{e.message}"
    nil
  end

  def extract_docx_text
    require "docx"

    content = ""
    @file.open do |file|
      doc = Docx::Document.open(file.path)
      doc.paragraphs.each do |paragraph|
        content += paragraph.text + "\n"
      end
    end
    content
  rescue => e
    Rails.logger.error "Error extracting DOCX text: #{e.message}"
    nil
  end

  def extract_xls_text
    require "roo"

    content = ""
    @file.open do |file|
      spreadsheet = Roo::Excel.new(file.path)
      spreadsheet.each_with_pagename do |name, sheet|
        content += "Sheet: #{name}\n"
        sheet.each do |row|
          content += row.join("\t") + "\n" if row.any?(&:present?)
        end
        content += "\n"
      end
    end
    content
  rescue => e
    Rails.logger.error "Error extracting XLS text: #{e.message}"
    nil
  end

  def extract_xlsx_text
    require "roo"

    content = ""
    @file.open do |file|
      spreadsheet = Roo::Excelx.new(file.path)
      spreadsheet.each_with_pagename do |name, sheet|
        content += "Sheet: #{name}\n"
        sheet.each do |row|
          content += row.join("\t") + "\n" if row.any?(&:present?)
        end
        content += "\n"
      end
    end
    content
  rescue => e
    Rails.logger.error "Error extracting XLSX text: #{e.message}"
    nil
  end

  def extract_txt_text
    @file.download.force_encoding("UTF-8")
  rescue => e
    Rails.logger.error "Error extracting TXT text: #{e.message}"
    nil
  end

  def extract_csv_text
    content = ""
    @file.open do |file|
      CSV.foreach(file.path, headers: true) do |row|
        content += row.to_h.values.join("\t") + "\n"
      end
    end
    content
  rescue => e
    Rails.logger.error "Error extracting CSV text: #{e.message}"
    nil
  end

  def format_chunk_with_metadata(chunk, chunk_number)
    metadata = {
      filename: @attachment.original_filename,
      content_type: @attachment.content_type,
      caption: @attachment.caption,
      chunk_number: chunk_number,
      work_order_title: @attachment.work_order.title
    }

    <<~TEXT
      --- DOCUMENT CHUNK #{chunk_number} ---
      File: #{metadata[:filename]}
      Type: #{metadata[:content_type]}
      Caption: #{metadata[:caption]}
      Work Order: #{metadata[:work_order_title]}
      --- CONTENT ---
      #{chunk.strip}
      --- END CHUNK #{chunk_number} ---
    TEXT
  end
end
