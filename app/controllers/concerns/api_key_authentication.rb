module ApiKeyAuthentication
  extend ActiveSupport::Concern

  included do
    # Usage: before_action :authenticate_api_key!
  end

  private

  def authenticate_api_key!
    api_key = request.headers["X-Api-Key"]
    expected_key = ENV["SCHEDULE_API_KEY"]
    unless expected_key.present? && ActiveSupport::SecurityUtils.secure_compare(api_key.to_s, expected_key)
      render json: { errors: [ "Unauthorized: Invalid or missing API key" ] }, status: :unauthorized
    end
  end
end
