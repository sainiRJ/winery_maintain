class GithubAuthService
  # GitHub OAuth and API endpoints
  ACCESS_TOKEN_URL = "https://github.com/login/oauth/access_token".freeze
  USER_INFO_URL = "https://api.github.com/user".freeze
  USER_EMAILS_URL = "https://api.github.com/user/emails".freeze

  # Sign in a user using GitHub OAuth.
  #
  # @param code [String] OAuth verification code
  # @return [UserInfo] User info
  def signin(code)
    oauth_token = exchange_code(code)
    user_info = fetch_user_info(oauth_token)
    user_info
  end

  private

  # Exchange an OAuth verification code for an access token.
  #
  # @param code [String] OAuth verification code
  # @return [Hash] Response containing access_token, token_type, and scope
  def exchange_code(code)
    uri = URI(ACCESS_TOKEN_URL)
    request = Net::HTTP::Post.new(uri).tap do |req|
      req["Accept"] = "application/json"
      req.body = URI.encode_www_form({
        client_id: ENV["AUTH_GITHUB_CLIENT_ID"],
        client_secret: ENV["AUTH_GITHUB_CLIENT_SECRET"],
        code: code
      })
    end

    make_request(request)
  end

  # Fetch user info from GitHub and convert it to UserInfo
  #
  # @param oauth_token [Hash] OAuth token response from GitHub, containing
  # access_token, token_type, and scope keys
  # @return [UserInfo] User info
  def fetch_user_info(oauth_token)
    # https://docs.github.com/en/rest/users/users#get-the-authenticated-user
    uri = URI(USER_INFO_URL)
    auth = "#{oauth_token["token_type"]} #{oauth_token["access_token"]}"
    request = Net::HTTP::Get.new(uri).tap do |req|
      req["Authorization"] = auth
    end

    data = make_request(request)

    # NB: GitHub user may not have a public email address, resultin in a nil
    # email filed in the /user response. To obtain the user's primary email
    # address, we must fetch the user's email addresses from the /user/emails
    # endpoint and use the primary email address.
    if data["email"].blank?
      email = fetch_primary_email(auth)
      data["email"] = email
    end

    convert_to_user_info(data)
  end

  # Fetch the primary email address from GitHub.
  #
  # @param auth [String] OAuth token
  # @return [String] Primary email address for the user
  def fetch_primary_email(auth)
    # https://docs.github.com/en/rest/users/emails#list-email-addresses-for-the-authenticated-user
    uri = URI(USER_EMAILS_URL)
    request = Net::HTTP::Get.new(uri).tap do |req|
      req["Authorization"] = auth
    end

    data = make_request(request)
    email_record = data.find { |er| er["primary"] }
    raise "GitHub user has no primary email address" if email_record.blank?
    raise "GitHub user's primary email address is not verified" unless email_record["verified"]

    email_record["email"]
  end

  # Convert GitHub user data to UserInfo
  #
  # @param data [Hash] Data hash with keys id, email, name, and login
  # @return [UserInfo] User info
  def convert_to_user_info(data)
    required_fields = [ "id", "email" ]
    missing_fields = required_fields.select { |field| data[field].blank? }
    if missing_fields.any?
      raise "Missing required GitHub user fields: #{missing_fields.join(', ')}"
    end

    AuthService::UserInfo.new(
      uid: data["id"],
      email: data["email"],
      name: data["name"] || data["login"], # fallback to gh handle
    )
  end

  def make_request(request)
    response = Net::HTTP.start(
      request.uri.hostname,
      request.uri.port,
      use_ssl: request.uri.scheme == "https",
    ) do |http|
      http.request(request)
    end

    unless response.is_a?(Net::HTTPSuccess)
      raise "GitHub API request failed: #{response.code} #{response.message}"
    end

    JSON.parse(response.body)
  end
end
