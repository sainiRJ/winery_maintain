module JwtAuthentication
  extend ActiveSupport::Concern

  included do
    before_action :authenticate_request!

    rescue_from JWT::DecodeError do |e|
      render_unauthorized("Invalid token")
    end

    rescue_from JWT::ExpiredSignature do |e|
      render_unauthorized("Token has expired")
    end
  end

  class_methods do
    def skip_authentication(**options)
      skip_before_action :authenticate_request!, **options
    end
  end

  attr_reader :current_user

  private

  def authenticate_request!
    header = request.headers["Authorization"]
    return render_unauthorized("Missing token") unless header

    parts = header.split(" ")
    if parts.length != 2 || parts.first != "Bearer"
      return render_unauthorized("Invalid Authorization header")
    end

    token = parts.last
    decoded = JWT.decode(
      token,
      Rails.application.credentials.secret_key_base,
      true, # Verify the token (i.e. check `exp` claim for expiration)
    )
    user_id = decoded.first["user_id"]
    @current_user = User.find_by(id: user_id)
    render_unauthorized("Invalid authorization") if @current_user.nil?
    # render_unauthorized("Account has been deleted") if @current_user.deleted?

  rescue JWT::ExpiredSignature
    render_unauthorized("Token expired")

  rescue JWT::DecodeError => e
    if Rails.env.production?
      render_unauthorized("Invalid token")
    else
      render_unauthorized("Invalid token: #{e.message}")
    end
  end

  def render_unauthorized(message)
    # Same format as ErrorHandling#render_error
    render json: { errors: [ message ] }, status: :unauthorized
  end
end
