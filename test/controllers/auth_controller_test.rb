require "test_helper"
require_relative "../support/github_auth_test_helper"

class AuthControllerTest < ActionDispatch::IntegrationTest
  include GithubAuthTestHelper

  setup do
    @code = GH_DEFAULTS[:code]
    setup_github_test_env
  end

  teardown do
    teardown_github_test_env
  end

  test "successful authentication returns jwt token" do
    stub_github_auth_success

    post provider_auth_url(provider: "github"), params: { code: @code }

    assert_response :success
    assert_not_nil response.parsed_body["token"]
  end

  test "authentication without code returns bad request" do
    post provider_auth_url(provider: "github"), params: { code: nil }

    assert_response :bad_request
    assert_response_error "param is missing or the value is empty or invalid: code"
  end
end
