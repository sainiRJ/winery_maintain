class JwtService
  EXPIRATION_TIME = 24.hours

  class << self
    def generate_token(user)
      JWT.encode(
        {
          user_id: user.id,
          exp: EXPIRATION_TIME.from_now.to_i
        },
        jwt_secret,
        "HS256"
      )
    end

    private

    def jwt_secret
      secret_key_base = Rails.application.credentials.secret_key_base
      if secret_key_base.nil?
        # Is RAILS_MASTER_KEY set?
        raise "missing secret_key_base"
      end

      secret_key_base
    end
  end
end
