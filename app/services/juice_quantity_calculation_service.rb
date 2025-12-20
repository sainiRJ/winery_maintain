require 'ostruct'

# Service for calculating juice quantity estimates using LLM analysis
#
# This service analyzes grape intake data including varietals, quantities,
# berry weights, cluster weights, and fruit conditions to provide accurate
# juice quantity estimates based on winemaking best practices.
class JuiceQuantityCalculationService
  class Error < StandardError; end

  # Input parameters for juice quantity calculation
  Input = Struct.new(
    :quantity_kg,              # [Decimal] Total weight of grapes in kg
    :vineyard_blocks_data,     # [Array<Hash>] Array of vineyard block data
    keyword_init: true
  )

  # Result containing the juice quantity estimates
  Result = Struct.new(
    :estimated_juice_yield,    # [String] Range like "650-720 liters"
    :breakdown,                # [Hash] Detailed breakdown with conservative, typical, optimistic
    keyword_init: true
  )

  def initialize(llm_service: AnthropicLlmService.new)
    @llm_service = llm_service
  end

  # Calculate juice quantity estimates using LLM analysis
  #
  # @param input [Input] Structured input parameters
  # @return [Result] Juice quantity estimates and breakdown
  # @raise [Error] If calculation fails
  def calculate(input)
    validate_input!(input)
    
    prompt = build_calculation_prompt(input)
    
    Rails.logger.info("Juice calculation prompt length: #{prompt.length} characters")
    Rails.logger.info("Juice calculation prompt preview: #{prompt[0..200]}...")
    
    # Check if prompt is too long (rough estimate: 1 token ≈ 4 characters)
    if prompt.length > 6000  # Conservative limit
      Rails.logger.warn("Prompt is very long (#{prompt.length} chars), may cause issues")
    end
    
    begin
      response_text = ""
      
      # Create a user message for the calculation request
      user_message = ChatMessages::UserMessage.build(content: "Calculate juice quantity estimates based on the provided grape intake data.")
      
      response = @llm_service.send_message(
        history: [user_message],
        system: prompt
      ) do |chunk|
        response_text += chunk if chunk.present?
      end
      
      # Create a mock response object for parsing
      mock_response = OpenStruct.new(
        content: [
          OpenStruct.new(text: response_text)
        ]
      )
      
      parse_llm_response(mock_response)
    rescue => e
      Rails.logger.error("Juice quantity calculation failed: #{e.message}")
      raise Error, "Failed to calculate juice quantity: #{e.message}"
    end
  end

  private

  def validate_input!(input)
    raise ArgumentError, "Total grape weight is required" if input.quantity_kg.blank?
    raise ArgumentError, "Total grape weight must be positive" if input.quantity_kg <= 0
    raise ArgumentError, "Vineyard blocks data is required" if input.vineyard_blocks_data.blank?
    
    input.vineyard_blocks_data.each do |block_data|
      raise ArgumentError, "Vineyard block is required" if block_data[:vineyard_block].blank?
      raise ArgumentError, "Percentage quantity is required" if block_data[:percentage_quantity].blank?
      raise ArgumentError, "Percentage quantity must be between 0 and 100" if block_data[:percentage_quantity] < 0 || block_data[:percentage_quantity] > 100
    end
    
    total_percentage = input.vineyard_blocks_data.sum { |block| block[:percentage_quantity] }
    raise ArgumentError, "Total percentage must equal 100%" if total_percentage != 100
  end

  def build_calculation_prompt(input)
    vineyard_blocks_text = input.vineyard_blocks_data.map do |block_data|
      block = block_data[:vineyard_block]
      fruit_condition = block_data[:fruit_condition]&.downcase
      # Map common variations to standard conditions
      mapped_condition = case fruit_condition
      when "bad", "poor" then "Poor"
      when "excellent", "great" then "Excellent"
      when "good", "fair" then "Good"
      else fruit_condition&.capitalize || "Not specified"
      end
      
      <<~BLOCK
        - **Vineyard Block**: #{block.name}
        - **Grape Varietal**: #{block.variety || 'Unknown'}
        - **Percentage**: #{block_data[:percentage_quantity]}%
        - **Berry Weight**: #{block_data[:berry_weight] || 'Not specified'} grams
        - **Cluster Weight**: #{block_data[:cluster_weight] || 'Not specified'} grams
        - **Fruit Condition**: #{mapped_condition}
      BLOCK
    end.join("\n")

    # Load the system prompt template
    prompt_template = File.read(Rails.root.join('config', 'prompts', 'juice_quantity_estimation_sys_prompt.txt'))
    
    # Replace placeholders with actual data
    prompt_template
      .gsub('[TOTAL_WEIGHT]', input.quantity_kg.to_s)
      .gsub('[VINEYARD_BLOCKS_DATA]', vineyard_blocks_text)
  end

  def parse_llm_response(response)
    response_text = response.content.first.text.strip
    
    # Try to extract JSON from the response
    json_match = response_text.match(/\{.*\}/m)
    if json_match
      json_text = json_match[0]
    else
      # If no JSON found, try to parse the entire response
      json_text = response_text
    end
    
    begin
      json_data = JSON.parse(json_text)
    rescue JSON::ParserError => e
      Rails.logger.error("Failed to parse LLM response: #{e.message}")
      Rails.logger.error("Response text: #{response_text}")
      raise Error, "Invalid response format from LLM"
    end
    
    # Validate required fields
    required_fields = ["estimated_juice_yield", "breakdown"]
    missing_fields = required_fields - json_data.keys
    if missing_fields.any?
      raise Error, "Missing required fields in LLM response: #{missing_fields.join(', ')}"
    end
    
    Result.new(
      estimated_juice_yield: json_data["estimated_juice_yield"],
      breakdown: json_data["breakdown"]
    )
  end
end
