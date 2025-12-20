require "test_helper"

class SortSupportTest < ActionDispatch::IntegrationTest
  class TestController < ActionController::API
    include ActionController::ImplicitRender
    include SortSupport

    def index
      render json: apply_sort(User.all, allowed_fields: %i[email name created_at])
    end
  end

  setup do
    # Add route to access test controller
    Rails.application.routes.draw do
      get "test" => "sort_support_test/test#index"
    end

    # Clear existing data
    User.destroy_all

    # Create test data
    @user1 = User.create!(email: "a@example.com", name: "Alice", password: "password")
    @user2 = User.create!(email: "b@example.com", name: "Bob", password: "password")
    @user3 = User.create!(email: "c@example.com", name: "Carol", password: "password")
  end

  teardown do
    Rails.application.reload_routes!
  end

  test "sorts by single field ascending" do
    get "/test", params: { sort: "email" }
    assert_response :success

    emails = response.parsed_body.map { |u| u["email"] }
    assert_equal [ "a@example.com", "b@example.com", "c@example.com" ], emails
  end

  test "sorts by single field descending" do
    get "/test", params: { sort: "-email" }
    assert_response :success

    emails = response.parsed_body.map { |u| u["email"] }
    assert_equal [ "c@example.com", "b@example.com", "a@example.com" ], emails
  end

  test "sorts by multiple fields" do
    # Create users with same names for testing secondary sort
    User.create!(email: "d@example.com", name: "Alice", password: "password")
    User.create!(email: "e@example.com", name: "Alice", password: "password")

    get "/test", params: { sort: "name,email" }
    assert_response :success

    users = response.parsed_body.map { |u| [ u["name"], u["email"] ] }
    assert_equal [
      [ "Alice", "a@example.com" ],
      [ "Alice", "d@example.com" ],
      [ "Alice", "e@example.com" ],
      [ "Bob", "b@example.com" ],
      [ "Carol", "c@example.com" ]
    ], users
  end

  test "ignores invalid sort fields" do
    get "/test", params: { sort: "invalid_field" }
    assert_response :success

    # Should return unsorted data since invalid field was ignored
    assert_equal User.pluck(:id), response.parsed_body.map { |u| u["id"] }
  end
end
