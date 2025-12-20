require "test_helper"

class PaginationSupportTest < ActionDispatch::IntegrationTest
  # Test controller that uses pagination support
  class TestController < ActionController::API
    include ActionController::ImplicitRender
    include PaginationSupport

    def index
      @items = paginate(User.all, default_per_page: 10, max_per_page: 20)
      # Also test `json.paginated` via test view template.
      render template: "pagination_support_test", formats: :json
    end
  end

  setup do
    # Add route to access test controller
    Rails.application.routes.draw do
      get "test" => "pagination_support_test/test#index"
    end

    # Add custom view path to load test view template from.
    TestController.append_view_path("test/controllers/concerns")

    # Wipe out existing fixtures
    User.destroy_all

    # Create test data
    30.times do |i|
      User.create!(
        email: "test#{i}@example.com",
        name: "Test User #{i}"
      )
    end
  end

  teardown do
    Rails.application.reload_routes!
  end

  test "paginates with default settings" do
    get "/test"
    assert_response :success

    # Verify response format
    assert_equal 10, response.parsed_body["items"].length
    assert_equal 1, response.parsed_body["pagination"]["current_page"]
    assert_equal 10, response.parsed_body["pagination"]["per_page"]
    assert_equal 30, response.parsed_body["pagination"]["total_count"]
    assert_equal 3, response.parsed_body["pagination"]["total_pages"]
  end

  test "paginates with custom page size" do
    get "/test", params: { per_page: 15 }
    assert_response :success

    assert_equal 15, response.parsed_body["items"].length
    assert_equal 15, response.parsed_body["pagination"]["per_page"]
    assert_equal 2, response.parsed_body["pagination"]["total_pages"]
  end

  test "enforces maximum page size" do
    get "/test", params: { per_page: 100 }
    assert_response :success

    assert_equal 20, response.parsed_body["items"].length
    assert_equal 20, response.parsed_body["pagination"]["per_page"]
  end

  test "handles empty result set" do
    User.destroy_all

    get "/test"
    assert_response :success

    assert_empty response.parsed_body["items"]
    assert_equal 0, response.parsed_body["pagination"]["total_count"]
    assert_equal 0, response.parsed_body["pagination"]["total_pages"]
  end

  test "sets correct pagination headers" do
    get "/test", params: { page: 2, per_page: 10 }
    assert_response :success

    # Verify X-Total-Count header
    assert_equal "30", response.headers["X-Total-Count"]

    # Parse Link header
    links = response.headers["Link"].split(", ").map do |link|
      # Extract URL and rel value using regex
      if link =~ /<(.+)>; rel="(.+)"/
        [ $2, $1 ] # [rel, url]
      end
    end.compact.to_h

    # Verify all required rels are present
    assert_equal 4, links.size
    assert_includes links, "first"
    assert_includes links, "prev"
    assert_includes links, "next"
    assert_includes links, "last"

    # Verify URLs have correct page numbers
    assert_match(/page=1/, links["first"])
    assert_match(/page=1/, links["prev"])
    assert_match(/page=3/, links["next"])
    assert_match(/page=3/, links["last"])

    # Verify per_page parameter is maintained
    links.each_value do |url|
      assert_match(/per_page=10/, url)
    end
  end

  test "preserves additional query parameters in Link headers" do
    get "/test", params: { page: 1, search: "test", sort: "email" }
    assert_response :success

    links = response.headers["Link"].split(", ")
    links.each do |link|
      assert_match(/search=test/, link)
      assert_match(/sort=email/, link)
    end
  end

  test "includes protocol and host in Link header URLs" do
    get "/test"
    assert_response :success

    links = response.headers["Link"].split(", ")
    links.each do |link|
      assert_match(%r{^<http://www\.example\.com/test\?}, link)
    end
  end
end
