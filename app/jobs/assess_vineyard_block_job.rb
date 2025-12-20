class AssessVineyardBlockJob < ApplicationJob
  queue_as :default

  def perform(vineyard_block_id, user_id: nil)
    vineyard_block = VineyardBlock.find_by(id: vineyard_block_id)
    return unless vineyard_block

    team = vineyard_block.team
    return unless team

    # Generate JWT token for the user (or first team user for system access)
    user = user_id ? User.find_by(id: user_id) : team.users.first
    return unless user

    jwt_token = JwtService.generate_token(user)

    # Call Python Brix API instead of Rails assessment service
    begin
      brix_service = BrixApiService.new(jwt_token: jwt_token)
      result = brix_service.trigger_vineyard_block_assessment(
        team_id: team.id,
        vineyard_block_id: vineyard_block.id
      )
      Rails.logger.info("Assessment triggered via Brix API for vineyard block #{vineyard_block_id}: #{result.inspect}")
    rescue BrixApiService::Error => e
      Rails.logger.error("Failed to trigger assessment via Brix API for vineyard block #{vineyard_block_id}: #{e.message}")
      # Re-raise to let job retry mechanism handle it
      raise e
    end
  end
end
