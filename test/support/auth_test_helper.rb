module AuthTestHelper
  # Sets up authentication for controller tests by creating a JWT token
  # and setting up the authorization header.
  #
  # @example
  #   test "should get index" do
  #     get user_url, headers: auth_as(@user), as: :json
  #     assert_response :success
  #   end
  #
  # @param user [User] the user to authenticate as
  # @return [Hash] headers hash containing the Authorization header
  def auth_as(user)
    token = JwtService.generate_token(user)
    { "Authorization" => "Bearer #{token}" }
  end
end
