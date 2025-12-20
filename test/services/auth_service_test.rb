require "test_helper"

class AuthServiceTest < ActiveSupport::TestCase
  setup do
    @code = "test_code"
    @uid = "12345"
    @email = "test@example.com"
    @name = "Test User"
    @user_info = AuthService::UserInfo.new(
      uid: @uid,
      email: @email,
      name: @name
    )
    @provider = "p:ok"

    @service = AuthService.new(providers: {
      @provider => Struct.new(:user_info) do
        def signin(code)
          user_info
        end
      end.new(@user_info),
      "p:kaboom" => Class.new do
        def signin(code)
          raise "Provider error"
        end
      end.new
    })
  end

  test "authenticates new user successfully" do
    result = @service.authenticate(@provider, @code)
    assert result.success?

    user = result.user
    assert_equal @email, user.email
    assert_equal @name, user.name

    identity = user.identities.find_by(provider: @provider)
    assert_equal @uid, identity.uid
  end

  test "authenticates existing user with matching identity" do
    existing_user = create_user_with_identity

    result = @service.authenticate(@provider, @code)
    assert result.success?
    assert_equal existing_user.id, result.user.id
  end

  test "links new identity to existing user by email" do
    existing_user = User.create!(email: @email, name: "Old Name")

    result = @service.authenticate(@provider, @code)
    assert result.success?

    assert_equal existing_user.id, result.user.id
    assert_equal 1, existing_user.identities.count
    assert_equal @provider, existing_user.identities.first.provider
    assert_equal @uid, existing_user.identities.first.uid
  end

  test "updates user email when changed in provider" do
    old_email = "old@example.com"
    existing_user = create_user_with_identity(email: old_email)

    result = @service.authenticate(@provider, @code)
    assert result.success?

    existing_user.reload
    assert_equal @email, existing_user.email
  end

  test "fails if a user's new email conflicts with another user" do
    # Create user A with an email that will conflict with user B's new email
    User.create!(email: @email, name: "Other User")
    # Create user B with an identity that matches an old email
    create_user_with_identity(email: "old@example.com")

    # Confirm that as user B authenticates and the social login provider returns
    # a new email, the social login fails as that email already belongs to A
    result = @service.authenticate(@provider, @code)
    assert_not result.success?
    assert_match(/associated with a different account/, result.error)
  end

  test "handles provider service errors" do
    result = @service.authenticate("p:kaboom", @code)
    assert_not result.success?
    assert_equal "Provider error", result.error
  end

  test "fails for unsupported provider" do
    result = @service.authenticate("unsupported", @code)
    assert_not result.success?
    assert_match(/Unsupported provider/, result.error)
  end

  test "maintains transaction integrity on error" do
    User.create!(email: @email, name: "Other User")
    existing_user = create_user_with_identity(email: "old@example.com")

    result = @service.authenticate(@provider, @code)
    assert_not result.success?

    # Verify no changes were persisted
    existing_user.reload
    assert_equal "old@example.com", existing_user.email
    assert_equal 1, Identity.where(provider: @provider).count
  end

  private

  def create_user_with_identity(email: @email)
    user = User.create!(email: email, name: @name)
    user.identities.create!(
      provider: @provider,
      uid: @uid
    )
    user
  end
end
