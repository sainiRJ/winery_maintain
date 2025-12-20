class AssessWineBatchJob < ApplicationJob
  queue_as :default

  def perform(wine_batch_id, user_id: nil)
    wine_batch = WineBatch.find_by(id: wine_batch_id)
    return unless wine_batch

    team = wine_batch.team
    return unless team

    # Generate JWT token for the user (or first team user for system access)
    user = user_id ? User.find_by(id: user_id) : team.users.first
    return unless user

    jwt_token = JwtService.generate_token(user)

    # Call Python Brix API instead of Rails assessment service
    begin
      brix_service = BrixApiService.new(jwt_token: jwt_token)
      result = brix_service.trigger_wine_batch_assessment(
        team_id: team.id,
        wine_batch_id: wine_batch.id
      )
      Rails.logger.info("Assessment triggered via Brix API for wine batch #{wine_batch_id}: #{result.inspect}")
    rescue BrixApiService::Error => e
      Rails.logger.error("Failed to trigger assessment via Brix API for wine batch #{wine_batch_id}: #{e.message}")
      # Re-raise to let job retry mechanism handle it
      raise e
    end
  end
end
