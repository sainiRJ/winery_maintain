# Service for calling Python Brix API endpoints
class BrixApiService
  class Error < StandardError; end

  def initialize(jwt_token: nil)
    @jwt_token = jwt_token
    # Default to HTTPS for production, HTTP for local development
    @base_url = ENV.fetch("BRIX_API_URL", "http://localhost:8000")
  end

  # Trigger wine batch assessment via Python Brix API
  #
  # @param team_id [Integer] Team ID
  # @param wine_batch_id [Integer] Wine batch ID
  # @return [Hash] Response with message, assessment_id, and status
  # @raise [Error] If the API request fails
  def trigger_wine_batch_assessment(team_id:, wine_batch_id:)
    url = "#{@base_url}/api/teams/#{team_id}/wine_batches/#{wine_batch_id}/trigger_assessment"
    make_request(:post, url)
  end

  # Trigger vineyard block assessment via Python Brix API
  #
  # @param team_id [Integer] Team ID
  # @param vineyard_block_id [Integer] Vineyard block ID
  # @return [Hash] Response with message, assessment_id, and status
  # @raise [Error] If the API request fails
  def trigger_vineyard_block_assessment(team_id:, vineyard_block_id:)
    url = "#{@base_url}/api/teams/#{team_id}/vineyard_blocks/#{vineyard_block_id}/trigger_assessment"
    make_request(:post, url)
  end

  private

  def make_request(method, url)
    uri = URI(url)
    request = case method
              when :post
                Net::HTTP::Post.new(uri)
              when :get
                Net::HTTP::Get.new(uri)
              else
                raise ArgumentError, "Unsupported HTTP method: #{method}"
              end

    # Set headers
    request["Content-Type"] = "application/json"
    request["Authorization"] = "Bearer #{@jwt_token}" if @jwt_token.present?

    # Make the request
    http = Net::HTTP.new(uri.hostname, uri.port)
    http.use_ssl = uri.scheme == "https"
    http.read_timeout = 300 # 5 minutes timeout for assessment generation
    
    # SSL verification settings
    if http.use_ssl?
      # In production, verify SSL certificates
      # In development, you might want to skip verification (not recommended for production)
      http.verify_mode = ENV.fetch("BRIX_API_VERIFY_SSL", "true") == "true" ? OpenSSL::SSL::VERIFY_PEER : OpenSSL::SSL::VERIFY_NONE
    end
    
    response = http.request(request)

    # Handle response
    unless response.is_a?(Net::HTTPSuccess)
      error_body = response.body rescue "Unable to read error body"
      Rails.logger.error "Brix API Error:"
      Rails.logger.error "URL: #{url}"
      Rails.logger.error "Status: #{response.code} #{response.message}"
      Rails.logger.error "Body: #{error_body.inspect}"
      raise Error, "Brix API request failed: #{response.code} #{response.message}"
    end

    JSON.parse(response.body)
  rescue JSON::ParserError => e
    Rails.logger.error "Brix API JSON parse error: #{e.message}"
    Rails.logger.error "Response body: #{response.body.inspect}"
    raise Error, "Failed to parse Brix API response: #{e.message}"
  rescue => e
    Rails.logger.error "Brix API request error: #{e.class} - #{e.message}"
    Rails.logger.error e.backtrace.join("\n")
    raise Error, "Brix API request failed: #{e.message}"
  end
end

