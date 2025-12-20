# frozen_string_literal: true

# Provides configurable pagination support for API controllers using RFC 5988
# Link headers.
#
# Views should render the pagination result with `json.paginated`.
# @see config/initializers/jbuilder_extensions.rb Implementation of the
# json.paginate method that works with this module's pagination metadata
#
# @example Basic usage with defaults
#   # app/controllers/decks_controller.rb
#   class DecksController < ApplicationController
#     include PaginationSupport
#
#     def index
#       @decks = paginate(current_user.decks)
#     end
#   end
#
#   # app/views/decks/index.json.jbuilder
#   json.paginated @decks, partial: "decks/deck", as: :deck
#
# @example Usage with custom pagination settings
#   class CardsController < ApplicationController
#     include PaginationSupport
#
#     def index
#       @cards = paginate(
#         current_user.cards,
#         default_per_page: 50,
#         max_per_page: 200
#       )
#     end
#   end
#
# Response includes pagination data in headers; example:
#   X-Total-Count: 81
#   Link: <http://api.example.com/decks?page=1&per_page=20>; rel="first",
#         <http://api.example.com/decks?page=1&per_page=20>; rel="prev",
#         <http://api.example.com/decks?page=3&per_page=20>; rel="next",
#         <http://api.example.com/decks?page=4&per_page=20>; rel="last"
module PaginationSupport
  extend ActiveSupport::Concern

  # Global defaults.
  DEFAULT_PAGE = 1
  DEFAULT_PER_PAGE = 25
  MAX_PER_PAGE = 100

  # Wrapper class for paginated results that includes metadata
  class PaginatedResult
    attr_reader :items, :current_page, :per_page, :total_count

    def initialize(items, current_page:, per_page:, total_count:)
      @items = items
      @current_page = current_page
      @per_page = per_page
      @total_count = total_count
    end

    def total_pages
      (total_count.to_f / per_page).ceil
    end

    def metadata
      {
        current_page: current_page,
        per_page: per_page,
        total_pages: total_pages,
        total_count: total_count
      }
    end
  end

  private

  # Paginates an ActiveRecord::Relation with configurable page sizes.
  #
  # @param scope [ActiveRecord::Relation] the base query to paginate
  # @param default_per_page [Integer] default number of items per page
  # @param max_per_page [Integer] maximum allowed items per page
  # @return [PaginatedResult] the paginated result
  def paginate(
    scope,
    default_per_page: DEFAULT_PER_PAGE,
    max_per_page: MAX_PER_PAGE
  )
    @page = [ params.fetch(:page, DEFAULT_PAGE).to_i, 1 ].max
    @per_page = [
      params.fetch(:per_page, default_per_page).to_i,
      max_per_page
    ].min

    # Calculate offset and total count
    offset = (@page - 1) * @per_page
    @total_count = scope.count
    @total_pages = (@total_count.to_f / @per_page).ceil

    set_pagination_headers

    PaginatedResult.new(
      scope.offset(offset).limit(@per_page),
      current_page: @page,
      per_page: @per_page,
      total_count: @total_count
    )
  end

  # Sets Link and X-Total-Count headers according to RFC 5988
  def set_pagination_headers
    response.headers["X-Total-Count"] = @total_count.to_s

    links = []
    links << %(<#{page_url(1)}>; rel="first")
    links << %(<#{page_url(@page - 1)}>; rel="prev") if @page > 1
    links << %(<#{page_url(@page + 1)}>; rel="next") if @page < @total_pages
    links << %(<#{page_url(@total_pages)}>; rel="last")

    response.headers["Link"] = links.join(", ")
  end

  # Builds the full URL for a given page, maintaining all query parameters
  # including the current per_page value
  #
  # @param page [Integer] the page number
  # @return [String] the full URL for the page
  def page_url(page)
    # Start with current query parameters
    params = request.query_parameters.dup

    # Update pagination parameters
    params[:page] = page
    params[:per_page] = @per_page

    # Build full URL with all parameters
    url_for(
      params.merge(
        only_path: false,
        host: request.host,
        protocol: request.protocol
      )
    )
  end
end
