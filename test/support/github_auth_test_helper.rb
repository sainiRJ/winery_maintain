module GithubAuthTestHelper
  # Default test values
  GH_DEFAULTS = {
    code: "test_code_123",
    access_token: "gho_test_token",
    user_id: 12345,
    email: "ghtest@cuvaide.com",
    name: "GH Test User",
    login: "ghtestuser"
  }.freeze

  # MARK: Setup & teardown helpers

  def setup_github_test_env
    # Store original env vars
    @original_gh_env = {
      client_id: ENV["AUTH_GITHUB_CLIENT_ID"],
      client_secret: ENV["AUTH_GITHUB_CLIENT_SECRET"]
    }

    # Set test env vars
    ENV["AUTH_GITHUB_CLIENT_ID"] = "test_client_id"
    ENV["AUTH_GITHUB_CLIENT_SECRET"] = "test_client_secret"
  end

  def teardown_github_test_env
    # Restore original env vars
    ENV["AUTH_GITHUB_CLIENT_ID"] = @original_gh_env[:client_id]
    ENV["AUTH_GITHUB_CLIENT_SECRET"] = @original_gh_env[:client_secret]
  end

  # MARK: Simple case stubs

  def stub_github_auth_success(overrides = {})
    options = GH_DEFAULTS.merge(overrides)

    # Token exchange
    stub_token_exchange(
      success: true,
      code: options[:code],
      token: options[:access_token],
    )

    # User info
    stub_user_info(
      token: options[:access_token],
      user_id: options[:user_id],
      email: options[:email],
      name: options[:name],
      login: options[:login]
    )
  end

  def stub_github_auth_failure(code: GH_DEFAULTS[:code])
    stub_token_exchange(success: false, code:)
  end

  def stub_github_auth_with_private_email(overrides = {})
    options = GH_DEFAULTS.merge(overrides)

    # Token exchange and user info with nil email, will trigger email lookup
    stub_github_auth_success(email: nil)
    stub_emails_request(
      token: options[:access_token],
      email: options[:email],
      verified: options.fetch(:verified, true),
      primary: options.fetch(:primary, true),
    )
  end

  # MARK: Individual step stubs
  # For more complex cases (e.g. fail a specific request)

  def stub_token_exchange(success:, code:, token: GH_DEFAULTS[:access_token])
    response = if success
      {
        status: 200,
        body: {
          access_token: token,
          token_type: "bearer",
          scope: "user:email"
        }.to_json
      }
    else
      {
        status: 400,
        body: {
          error: "bad_verification_code",
          error_description: "The code passed is incorrect or expired."
        }.to_json
      }
    end

    stub_request(:post, GithubAuthService::ACCESS_TOKEN_URL)
      .with(
        body: {
          client_id: ENV["AUTH_GITHUB_CLIENT_ID"],
          client_secret: ENV["AUTH_GITHUB_CLIENT_SECRET"],
          code: code
        }
      )
      .to_return(
        response.merge(
          headers: { "Content-Type" => "application/json" }
        )
      )
  end

  def stub_user_info(token:, user_id:, email:, name:, login:)
    stub_request(:get, GithubAuthService::USER_INFO_URL)
      .with(headers: { "Authorization" => "bearer #{token}" })
      .to_return(
        status: 200,
        body: {
          id: user_id,
          email: email,
          name: name,
          login: login
        }.to_json,
        headers: { "Content-Type" => "application/json" }
      )
  end

  def stub_emails_request(token:, email:, verified: true, primary: true)
    stub_request(:get, GithubAuthService::USER_EMAILS_URL)
      .with(headers: { "Authorization" => "bearer #{token}" })
      .to_return(
        status: 200,
        body: [
          {
            email:,
            primary:,
            verified:
          }
        ].to_json,
        headers: { "Content-Type" => "application/json" }
      )
  end
end
