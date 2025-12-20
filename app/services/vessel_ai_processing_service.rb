require 'ostruct'
require 'base64'
require 'pathname'
require 'marcel'
require 'tempfile'
require 'image_processing/mini_magick'

class VesselAiProcessingService
  include ActiveModel::Model
  include ActiveModel::Attributes

  FALLBACK_ERROR_MESSAGE = 'Unable to process vessel data automatically. Please review the input and try another method.'

  attribute :input_type, :string
  attribute :input_data, :string
  attribute :files, default: []
  attribute :voice_recording_url, :string
  attribute :photo_url, :string
  attribute :qr_scan_data, :string
  attribute :text_description, :string

  def initialize(attributes = {})
    super
    begin
      @anthropic_service = AnthropicLlmService.new
    rescue => e
      Rails.logger.warn "Failed to initialize AnthropicLlmService: #{e.message}"
      @anthropic_service = nil
    end
  end

  def process
    case input_type
    when 'files'
      process_files
    when 'photos'
      process_photos
    when 'voice'
      process_voice
    when 'qr'
      process_qr_scan
    when 'text'
      process_text
    else
      { error: 'Invalid input type' }
    end
  end

  def build_llm_user_message(prompt)
    prepared_photo = prepare_photo_for_llm(photo_url) if input_type == 'photos' && photo_url.present? && File.exist?(photo_url)

    if prepared_photo
      [{
        role: "user",
        content: [
          {
            type: "image",
            source: {
              type: "base64",
              media_type: prepared_photo[:media_type],
              data: prepared_photo[:data]
            }
          },
          {
            type: "text",
            text: prompt
          }
        ]
      }]
    else
      [{
        role: "user",
        content: [
          {
            type: "text",
            text: prompt
          }
        ]
      }]
    end
  end

  private

  def prepare_photo_for_llm(photo_path)
    media_type = detect_photo_media_type(photo_path)
    processed_path = photo_path
    temp_file = nil

    if %w[image/heic image/heif].include?(media_type)
      temp_file = convert_heic_photo_to_jpeg(photo_path)
      return nil unless temp_file

      processed_path = temp_file.path
      media_type = 'image/jpeg'
    end

    image_data = Base64.strict_encode64(File.binread(processed_path))
    { media_type:, data: image_data }
  rescue => e
    Rails.logger.error("Failed to prepare photo for LLM: #{e.message}")
    nil
  ensure
    temp_file&.close!
  end

  def detect_photo_media_type(photo_path)
    detected = File.open(photo_path, 'rb') do |file|
      Marcel::MimeType.for(file, name: File.basename(photo_path))
    end

    if detected.blank? || detected == 'application/octet-stream'
      fallback = Marcel::MimeType.for(Pathname.new(photo_path), fallback: nil)
      detected = fallback if fallback.present?
    end

    detected.presence || 'image/jpeg'
  rescue => e
    Rails.logger.warn("Photo media type detection failed (#{e.class}): #{e.message}")
    'image/jpeg'
  end

  def convert_heic_photo_to_jpeg(photo_path)
    temp_file = Tempfile.new(%w[converted_photo .jpg])
    temp_file.binmode

    ImageProcessing::MiniMagick
      .source(photo_path)
      .convert('jpg')
      .quality(85)
      .call(destination: temp_file.path)

    temp_file
  rescue => e
    Rails.logger.error("HEIC photo conversion failed: #{e.message}")
    temp_file&.close!
    nil
  end

  def expand_vessel_entries(vessels)
    vessels.each_with_object([]) do |raw_vessel, expanded|
      vessel_hash = raw_vessel.is_a?(Hash) ? raw_vessel.deep_stringify_keys : {}
      repeat_info = extract_repeat_info(vessel_hash)
      vessel_hash.delete('repeat')
      vessel_hash.delete('quantity')
      vessel_hash.delete('count')
      vessel_hash['specifications'] = normalize_specifications(vessel_hash['specifications'])

      if repeat_info
        expanded.concat(build_repeated_vessels(vessel_hash, repeat_info))
      else
        expanded << finalize_vessel(vessel_hash)
      end
    end
  end

  def extract_repeat_info(vessel_hash)
    repeat_data = vessel_hash['repeat']
    quantity_data = vessel_hash['quantity'] || vessel_hash['count']

    if repeat_data.is_a?(Hash)
      repeat_hash = repeat_data.deep_stringify_keys
      count = parse_positive_integer(repeat_hash['count'] || repeat_hash['quantity'] || quantity_data)
      return nil unless count

      {
        count: count,
        start: parse_positive_integer(repeat_hash['start']) || 1,
        id_format: repeat_hash['id_format'],
        name_format: repeat_hash['name_format']
      }
    else
      count = parse_positive_integer(repeat_data) || parse_positive_integer(quantity_data)
      return nil unless count

      {
        count: count,
        start: 1,
        id_format: nil,
        name_format: nil
      }
    end
  end

  def parse_positive_integer(value)
    return nil if value.nil?

    number =
      if value.is_a?(Numeric)
        value.to_i
      else
        cleaned = value.to_s.strip
        return nil unless cleaned.match?(/\A\d+\z/)
        cleaned.to_i
      end

    number.positive? ? number : nil
  end

  def build_repeated_vessels(base_vessel, repeat_info)
    count = repeat_info[:count]
    start_index = repeat_info[:start] || 1
    id_format = repeat_info[:id_format]
    name_format = repeat_info[:name_format]

    Array.new(count) do |offset|
      sequence = start_index + offset
      vessel_clone = base_vessel.deep_dup
      vessel_clone['id'] = sequence_value(base_vessel['id'], id_format, sequence, '-', 'vessel')
      vessel_clone['name'] = sequence_value(base_vessel['name'], name_format, sequence, ' ', 'Vessel')
      finalize_vessel(vessel_clone)
    end
  end

  def sequence_value(base_value, format_override, sequence, default_separator, fallback_prefix)
    return apply_sequence_placeholder(format_override, sequence) if format_override.present?

    base = base_value.to_s
    return apply_sequence_placeholder(base, sequence) if base.include?('{n}') || base.include?('{index}')

    if base.match?(/(\d+)\s*$/)
      return base.sub(/(\d+)\s*$/) { sequence.to_s }
    end

    if base.blank?
      separator = default_separator == ' ' ? ' ' : '-'
      return "#{fallback_prefix}#{separator}#{sequence}"
    end

    separator =
      if default_separator == ' '
        base.end_with?(' ') ? '' : ' '
      else
        base.end_with?('-') ? '' : '-'
      end

    "#{base}#{separator}#{sequence}"
  end

  def apply_sequence_placeholder(template, sequence)
    template.to_s
            .gsub(/\{n(?::(?<pad>\d+))?\}/) do
              pad = Regexp.last_match[:pad]
              pad ? sequence.to_s.rjust(pad.to_i, '0') : sequence.to_s
            end
            .gsub(/\{index(?::(?<pad>\d+))?\}/) do
              pad = Regexp.last_match[:pad]
              value = sequence - 1
              pad ? value.to_s.rjust(pad.to_i, '0') : value.to_s
            end
  end

  def finalize_vessel(vessel_hash)
    vessel_hash['status'] = vessel_hash['status'].presence || 'ready'
    vessel_hash['source'] = vessel_hash['source'].presence || 'Input'
    vessel_hash['specifications'] = normalize_specifications(vessel_hash['specifications'])
    vessel_hash
  end

  def normalize_specifications(spec_hash)
    spec = spec_hash.is_a?(Hash) ? spec_hash.deep_stringify_keys : {}

    {
      'dimensions' => spec['dimensions'].presence || 'Not specified',
      'temperature_control' => spec['temperature_control'].presence || 'Not specified',
      'mixing_capability' => spec['mixing_capability'].presence || 'Not specified'
    }
  end

  def process_files
    # Parse input_data if it's a JSON string
    files_to_process = if input_data.present?
      JSON.parse(input_data)
    else
      files
    end
    
    return { error: 'No files provided' } if files_to_process.empty?

    extracted_data = []
    
    files_to_process.each do |file|
      case file['content_type'] || file[:content_type]
      when /excel|spreadsheet/
        extracted_data << process_excel_file(file)
      when /pdf/
        extracted_data << process_pdf_file(file)
      when /image/
        extracted_data << process_image_file(file)
      else
        extracted_data << process_text_file(file)
      end
    end

    Rails.logger.info("Extracted data: #{extracted_data.join("\n\n")}")
    generate_vessel_data(extracted_data.join("\n\n"))
  end

  def process_photos
    return { error: 'No photo provided' } if photo_url.blank?

    # Extract text from image using OCR
    ocr_text = extract_text_from_image(photo_url)
    generate_vessel_data(ocr_text)
  end

  def process_voice
    return { error: 'No voice recording provided' } if voice_recording_url.blank?

    # Convert speech to text
    transcribed_text = transcribe_audio(voice_recording_url)
    generate_vessel_data(transcribed_text)
  end

  def process_qr_scan
    return { error: 'No QR data provided' } if qr_scan_data.blank?

    generate_vessel_data(qr_scan_data)
  end

  def process_text
    return { error: 'No text description provided' } if text_description.blank?

    generate_vessel_data(text_description)
  end

  def process_excel_file(file)
    # Parse Excel file and extract vessel data
    file_path = file.is_a?(Hash) ? file['temp_path'] || file[:temp_path] : file.path
    
    if File.exist?(file_path)
      workbook = Roo::Spreadsheet.open(file_path)
      sheet = workbook.sheet(0)
      
      headers = sheet.row(1)
      vessel_data = []
      
      (2..sheet.last_row).each do |i|
        row = sheet.row(i)
        next if row.all?(&:blank?)
        
        vessel_data << headers.zip(row).to_h
      end
      
      vessel_data.to_json
    else
      "Mock Excel data from #{file['filename'] || file[:filename] || 'unknown file'}"
    end
  end

  def process_pdf_file(file)
    # Extract text from PDF
    file_path = file.is_a?(Hash) ? file['temp_path'] || file[:temp_path] : file.path
    
    if File.exist?(file_path)
      reader = PDF::Reader.new(file_path)
      text = reader.pages.map(&:text).join("\n")
      
      # Use AI to extract vessel information from PDF text
      extract_vessel_info_from_text(text)
    else
      "Mock PDF data from #{file['filename'] || file[:filename] || 'unknown file'}"
    end
  end

  def process_image_file(file)
    # Use OCR to extract text from image
    file_path = file.is_a?(Hash) ? file['temp_path'] || file[:temp_path] : file.path
    
    if File.exist?(file_path)
      extract_text_from_image(file_path)
    else
      "Mock image data from #{file['filename'] || file[:filename] || 'unknown file'}"
    end
  end

  def process_text_file(file)
    file_path = file.is_a?(Hash) ? file['temp_path'] || file[:temp_path] : file.path
    
    if File.exist?(file_path)
      File.read(file_path)
    else
      "Mock text data from #{file['filename'] || file[:filename] || 'unknown file'}"
    end
  end

  def extract_text_from_image(image_path)
    # This would integrate with an OCR service like Google Vision API or Tesseract
    # For now, return a placeholder
    "Vessel data extracted from image: #{File.basename(image_path)}"
  end

  def transcribe_audio(audio_url)
    begin
      whisper_service = WhisperService.new
      transcription = whisper_service.transcribe_audio(audio_url)
      Rails.logger.info("Voice transcription output: #{transcription}")
      transcription
    rescue => e
      Rails.logger.error("Audio transcription failed: #{e.message}")
      "Voice transcription failed: #{e.message}"
    end
  end

  def extract_vessel_info_from_text(text)
    # Use AI to extract vessel information from unstructured text
    prompt = build_extraction_prompt(text)
    generate_ai_response(prompt)
  end

  def generate_vessel_data(input_text)
    prompt = build_vessel_generation_prompt(input_text)
    ai_response = generate_ai_response(prompt)
    Rails.logger.info("AI response: #{ai_response}")
    
    begin
      # Clean the AI response to remove markdown formatting
      cleaned_response = clean_json_response(ai_response)
      parsed_data = JSON.parse(cleaned_response)
      format_vessel_data(parsed_data)
    rescue JSON::ParserError => e
      Rails.logger.info("JSON parsing error: #{e.message}")
      Rails.logger.info("AI response: #{ai_response}")
      # Fallback to structured generation if JSON parsing fails
      generate_structured_vessel_data(input_text)
    end
  end

  def build_extraction_prompt(text)
    <<~PROMPT
      You are a wine industry expert. Extract vessel information from the following text and return it in a structured format.

      Text to analyze:
      #{text}

      Please extract:
      - Vessel names/identifiers
      - Types (tank, barrel, vat, etc.)
      - Capacities and units
      - Materials (stainless steel, oak, concrete, etc.)
      - Locations
      - Any other relevant specifications

      Return the data as a JSON array of vessel objects.
    PROMPT
  end

  def build_vessel_generation_prompt(input_text)
    # Truncate and clean input text to prevent API errors
    truncated_input = (input_text || '').to_s.truncate(1500)
    
    # Clean the input to remove problematic characters
    cleaned_input = truncated_input.gsub(/[^\w\s\-.,:;()\[\]{}'"]/, ' ').squeeze(' ')
    photo_context = ""
    photo_instructions = ""

    if input_type == 'photos' && photo_url.present?
      photo_context = "PHOTO_URL: #{photo_url}\n"
      photo_instructions = <<~INSTRUCTIONS
        - A photo has been provided at the URL above. Examine the image carefully to determine how many vessels are present.
        - Identify the vessel type based on visual cues (e.g., barrels vs tanks). If uncertain, choose the closest match from the allowed types.
        - Create one vessel entry per visible vessel; do not rely on a quantity field for photo inputs.
        - Use sequential numbering for vessel names when no explicit identifiers are visible (e.g., "Barrel 1", "Barrel 2", ...).
        - If specific attributes such as toast level or material are visually apparent, include them; otherwise mark them as "Not specified".
        - If you cannot confidently determine the number or details of vessels from the photo or accompanying text, return an empty "vessels" array and set all summary counts to 0. Do not guess or invent vessels.
      INSTRUCTIONS
    end
    
    <<~PROMPT
      You are a wine industry expert AI assistant. Extract vessel information ONLY from the provided input text. Do not generate or invent any additional data.

      Input text:
      #{photo_context}#{cleaned_input}

      Instructions:
      - Extract ONLY the vessel information that is explicitly mentioned in the input text
      - Use the exact names, types, capacities, materials, and locations as provided
      - For units: extract from capacity (e.g., "1000L" = "liters", "500gal" = "gallons", "50 barrels" = "barrels")
      - If unit is not specified, use "gallons" as default
      - If information is missing, use "Not specified" or null
      - When the input specifies a quantity greater than 1 (e.g., "50 barrels"), do NOT list every vessel explicitly. Instead:
        - Return a single vessel entry that describes the shared attributes
        - Include a "repeat" object with { "count": <quantity>, "name_format": "Base Name {n}", "id_format": "base-id-{n}", "start": 1 }
        - Use {n} as a 1-based placeholder that our system will expand into sequential ids and names
        - Only enumerate individual vessels when analyzing photos or when each vessel has distinct attribute differences that must be preserved
      #{photo_instructions}
      - Do not add any additional vessels not mentioned in the input
      - Do not generate realistic data - only use what's provided
      - Count only the vessels actually mentioned in the input
      - The summary total must equal the exact number of vessels in the input
      - Do not invent or add extra vessels
      - Return ONLY valid JSON without any markdown formatting, code blocks, or additional text

      Return ONLY this JSON structure (no markdown, no code blocks):
      {
        "vessels": [
          {
            "id": "extract_from_input",
            "name": "exact_name_from_input",
            "type": "Fermentation Tank",
            "capacity": "exact_capacity_from_input",
            "unit": "exact_unit_from_input_or_gallons",
            "material": "exact_material_from_input_or_not_specified",
            "location": "exact_location_from_input",
            "status": "ready",
            "source": "Input",
            "original": "exact_text_from_input",
            "specifications": {
              "dimensions": "extract_from_input_or_not_specified",
              "temperature_control": "extract_from_input_or_not_specified",
              "mixing_capability": "extract_from_input_or_not_specified"
            }
          }
        ],
        "summary": {
          "total": "count_of_actual_vessels_in_input",
          "ready": "count_of_actual_vessels_in_input",
          "attention": 0,
          "review": 0
        },
        "input_sources": [
          {"name": "Input", "count": "count_of_actual_vessels_in_input"}
        ]
      }

            IMPORTANT: The "type" field must be EXACTLY one of these values:
            - "Fermentation Tank" (for tanks, fermentation vessels, stainless steel tanks)
            - "Oak Barrel" (for barrels, oak barrels, wine barrels)
            - "Concrete Tank" (for concrete vessels, concrete tanks)
            - "Custom" (for any other vessel type not listed above)
            
            IMPORTANT: The "unit" field must be EXACTLY one of these values:
            - "gallons" (for gallon measurements)
            - "liters" (for liter/litre measurements)
            - "barrels" (for barrel measurements)
    PROMPT
  end

  def generate_structured_vessel_data(_input_text)
    Rails.logger.warn("AI vessel processing returned unparseable output; falling back to failure response")

    {
      'error' => FALLBACK_ERROR_MESSAGE,
      'errors' => [FALLBACK_ERROR_MESSAGE],
      'vessels' => [],
      'summary' => {
        'total' => 0,
        'ready' => 0,
        'attention' => 0,
        'review' => 0
      },
      'input_sources' => []
    }
  end

  def format_vessel_data(parsed_data)
    raw_vessels = Array(parsed_data['vessels'] || parsed_data[:vessels])
    vessels = expand_vessel_entries(raw_vessels)
    summary = default_summary(vessels)
    input_sources = default_input_sources(vessels)

    {
      'vessels' => vessels,
      'summary' => summary,
      'input_sources' => input_sources
    }
  end

  def default_summary(vessels = [])
    # Calculate summary from actual vessel data
    {
      'total' => vessels.length,
      'ready' => vessels.count { |v| v['status'] == 'ready' || v[:status] == 'ready' },
      'attention' => vessels.count { |v| v['status'] == 'attention' || v[:status] == 'attention' },
      'review' => vessels.count { |v| v['status'] == 'review' || v[:status] == 'review' }
    }
  end

  def default_input_sources(vessels = [])
    # Calculate input sources from actual vessel data
    sources = vessels.group_by { |v| v['source'] || v[:source] || 'Input' }
    sources.map { |name, vessels| { 'name' => name, 'count' => vessels.length } }
  end

  def generate_ai_response(prompt)
    unless @anthropic_service
      raise AnthropicLlmService::Error, "Anthropic service unavailable"
    end

    if ENV["ANTHROPIC_API_KEY"] == "dummy"
      raise AnthropicLlmService::Error, "Anthropic API key is not configured"
    end

    response_text = ""

    # Create a simple chat message for the AI service
    message_obj = OpenStruct.new
    service_instance = self
    message_obj.define_singleton_method(:to_llm_format) do
      service_instance.build_llm_user_message(prompt)
    end

    history = [message_obj]

    system_prompt = "You are a wine industry expert AI assistant specializing in vessel management and winery operations. Generate accurate, realistic vessel data based on user input."

    @anthropic_service.send_message(history: history, system: system_prompt) do |chunk|
      response_text += chunk.to_s if chunk
    end

    response_text
  rescue AnthropicLlmService::Error => e
    Rails.logger.error "Anthropic service error: #{e.message}"
    raise
  rescue Faraday::BadRequestError => e
    Rails.logger.error "Anthropic API 400 error: #{e.message}"
    raise
  rescue => e
    Rails.logger.error "Unexpected error in AI service: #{e.class.name}: #{e.message}"
    raise
  end

  def clean_json_response(response)
    # Remove markdown code blocks and extra whitespace
    cleaned = response.to_s.strip
    
    # Remove ```json and ``` markers
    cleaned = cleaned.gsub(/^```json\s*/, '')
    cleaned = cleaned.gsub(/\s*```$/, '')
    
    # Remove any leading/trailing whitespace
    cleaned.strip
  end

  def generate_mock_ai_response(_prompt)
    failure_payload = {
      "error" => FALLBACK_ERROR_MESSAGE,
      "errors" => [FALLBACK_ERROR_MESSAGE],
      "vessels" => [],
      "summary" => default_summary([]),
      "input_sources" => []
    }

    failure_payload.to_json
  end

end
