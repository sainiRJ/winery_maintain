require "net/http"

class AuthService
  # MARK: Support types
  AuthResult = Struct.new(:user, :error) do
    def self.success(user)
      new(user, nil)
    end

    def self.failure(error)
      new(nil, error)
    end

    def success?
      error.nil?
    end
  end

  UserInfo = Struct.new(:uid, :email, :name)

  def initialize(providers: nil)
    @providers = providers || {
      "github" => GithubAuthService.new,
      "google" => GoogleAuthService.new
    }
  end

  # MARK: Public methods

  # Authenticate a user using an OAuth verification code.
  #
  # @param [String] provider Identity provider name
  # @param [String] code OAuth verification code
  # @return [AuthResult] Result of authentication
  def authenticate(provider, code)
    auth_provider = @providers[provider]
    raise "Unsupported provider: #{provider}" unless auth_provider

    user_info = auth_provider.signin(code)

    ActiveRecord::Base.transaction do
      user = find_or_create_user(provider, user_info)
      create_or_update_social_login(provider, user, user_info)

      AuthResult.success(user)
    end
  rescue => e
    Rails.logger.warn("AuthService#authenticate(#{provider}) failure: #{e.message}")
    AuthResult.failure(e.message)
  end

  # MARK: Private methods

  private

  # Find or create user by identity.
  #
  # @param [String] provider Identity provider
  # @param [UserInfo] user_info User info
  # @return [User] Found or created user
  def find_or_create_user(provider, user_info)
    identity = Identity.find_by(
      provider:,
      uid: user_info.uid
    )

    if identity
      user = identity.user

      # Handle edge case where identity has a different email than the one
      # currently associated with the user (e.g. user updated their email).
      if user.email != user_info.email
        # Check if new email belongs to another user
        if User.exists?(email: user_info.email)
          raise "This email is associated with a different account. Please contact support."
        end

        Rails.logger.info("Updating user #{user.id} email from #{user.email} to #{user_info.email}")
        user.update!(email: user_info.email)
      end
      user
    end

    # Social login not found; try to find or create a new user by email.
    #
    # Assumes provider does not allow a user to complete an OAuth flow with
    # an unverified email.
    User.find_or_create_by!(email: user_info.email) do |u|
      Rails.logger.info("Created user #{u.id} with email #{u.email} from #{provider} user with id #{user_info.uid}")
      u.name = user_info.name
    end
  end

  # Create or update social login.
  #
  # @param [String] provider Identity provider
  # @param [User] user User
  # @param [UserInfo] user_info User info
  def create_or_update_social_login(provider, user, user_info)
    # Assumes provider ID never changes for a given user.
    Identity.find_or_create_by!(user:, provider:) do |identity|
      identity.uid = user_info.uid
    end
  end
end
