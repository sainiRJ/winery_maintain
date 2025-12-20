# app/services/google_auth_service.rb
class GoogleAuthService
  # Google OAuth and API endpoints
  TOKEN_URL = "https://oauth2.googleapis.com/token".freeze
  USER_INFO_URL = "https://www.googleapis.com/oauth2/v3/userinfo".freeze

  # Sign in a user using Google OAuth.
  #
  # @param code [String] OAuth verification code
  # @return [AuthService::UserInfo] User info
  def signin(code)
    oauth_token = exchange_code(code)
    user_info = fetch_user_info(oauth_token)
    user_info
  end

  private

  # Exchange an OAuth verification code for an access token.
  #
  # @param code [String] OAuth verification code
  # @return [Hash] Response containing access_token and token_type
  def exchange_code(code)
    uri = URI(TOKEN_URL)
    request = Net::HTTP::Post.new(uri).tap do |req|
      req["Content-Type"] = "application/x-www-form-urlencoded"
      req.body = URI.encode_www_form({
        code: code,
        client_id: ENV["AUTH_GOOGLE_CLIENT_ID"],
        client_secret: ENV["AUTH_GOOGLE_CLIENT_SECRET"],
        redirect_uri: ENV["AUTH_GOOGLE_REDIRECT_URI"],
        grant_type: "authorization_code"
      })
    end

    make_request(request)
  end

  # Fetch user info from Google and convert it to UserInfo
  #
  # @param oauth_token [Hash] OAuth token response from Google
  # @return [AuthService::UserInfo] User info
  def fetch_user_info(oauth_token)
    uri = URI(USER_INFO_URL)
    request = Net::HTTP::Get.new(uri).tap do |req|
      req["Authorization"] = "#{oauth_token["token_type"]} #{oauth_token["access_token"]}"
    end

    data = make_request(request)
    convert_to_user_info(data)
  end

  # Convert Google user data to UserInfo
  #
  # @param data [Hash] Data hash with keys sub, email, name, and email_verified
  # @return [UserInfo] User info
  def convert_to_user_info(data)
    required_fields = [ "sub", "email", "email_verified" ]
    missing_fields = required_fields.select { |field| data[field].blank? }
    if missing_fields.any?
      raise "Missing required Google user fields: #{missing_fields.join(", ")}"
    end

    # Google requires email verification for OAuth
    unless data["email_verified"]
      raise "Google account email is not verified"
    end

    AuthService::UserInfo.new(
      uid: data["sub"],
      email: data["email"],
      name: data["name"]
    )
  end

  def make_request(request)
    response = Net::HTTP.start(
      request.uri.hostname,
      request.uri.port,
      use_ssl: request.uri.scheme == "https"
    ) do |http|
      http.request(request)
    end

    unless response.is_a?(Net::HTTPSuccess)
      raise "Google API request failed: #{response.code} #{response.message}"
      Rails.logger.error "Google API Error:"
      Rails.logger.error "Status: #{response.code} #{response.message}"
      Rails.logger.error "Body: #{error_body.inspect}"
    end

    JSON.parse(response.body)
  end
end
