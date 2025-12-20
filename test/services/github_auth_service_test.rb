require "test_helper"
require_relative "../support/github_auth_test_helper"

class GithubAuthServiceTest < ActiveSupport::TestCase
  include GithubAuthTestHelper

  setup do
    @code = GH_DEFAULTS[:code]
    @user_id = GH_DEFAULTS[:user_id]
    @email = GH_DEFAULTS[:email]
    @name = GH_DEFAULTS[:name]
    @login = GH_DEFAULTS[:login]

    setup_github_test_env
  end

  teardown do
    teardown_github_test_env
  end

  test "signin with public email succeeds" do
    stub_github_auth_success

    user_info = GithubAuthService.new.signin(@code)

    assert_equal @user_id, user_info.uid
    assert_equal @email, user_info.email
    assert_equal @name, user_info.name
  end

  test "signin with private email fetches primary email" do
    stub_github_auth_with_private_email

    user_info = GithubAuthService.new.signin(@code)

    assert_equal @user_id, user_info.uid
    assert_equal @email, user_info.email
    assert_equal @name, user_info.name
  end

  test "signin uses login as name when name is nil" do
    stub_github_auth_success(name: nil)

    user_info = GithubAuthService.new.signin(@code)

    assert_equal @login, user_info.name
  end

  test "signin fails with invalid code" do
    stub_github_auth_failure(code: "invalid_code")

    error = assert_raises(RuntimeError) do
      GithubAuthService.new.signin("invalid_code")
    end

    assert_match(/GitHub API request failed/, error.message)
  end

  test "signin fails when user info request fails" do
    stub_token_exchange(success: true, code: @code)
    stub_request(:get, GithubAuthService::USER_INFO_URL)
      .to_return(status: 401, body: { message: "Bad credentials" }.to_json)

    error = assert_raises(RuntimeError) do
      GithubAuthService.new.signin(@code)
    end

    assert_match(/GitHub API request failed/, error.message)
  end

  test "signin fails when primary email is not verified" do
    stub_github_auth_with_private_email(verified: false)

    error = assert_raises(RuntimeError) do
      GithubAuthService.new.signin(@code)
    end

    assert_match(/GitHub user's primary email address is not verified/, error.message)
  end

  test "signin fails when no primary email exists" do
    stub_github_auth_with_private_email(primary: false)

    error = assert_raises(RuntimeError) do
      GithubAuthService.new.signin(@code)
    end

    assert_match(/GitHub user has no primary email address/, error.message)
  end
end
