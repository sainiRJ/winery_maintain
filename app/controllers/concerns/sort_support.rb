# frozen_string_literal: true

# Provides configurable sorting support for API controllers.
#
# Simple sorting by model attributes:
#   sort=created_at        # ascending
#   sort=-created_at       # descending
#   sort=title,-created_at # multiple sort criteria
#
# @example Basic usage with defaults
#   # app/controllers/decks_controller.rb
#   class DecksController < ApplicationController
#     include SortSupport
#
#     def index
#       @decks = apply_sort(current_user.decks)
#     end
#   end
#
# @example Custom sorting logic
#   def index
#     scope = current_user.decks
#     if sort_requested?(:cards_due)
#       # Custom sort by number of cards due for review
#       scope = scope.left_joins(:cards)
#         .where("cards.next_review_at <= ?", Time.current)
#         .group("decks.id")
#         .order("COUNT(cards.id) #{sort_direction(:cards_due)}")
#     else
#       # Fall back to standard attribute sorting
#       scope = apply_sort(scope)
#     end
#     @decks = scope
#   end
module SortSupport
  extend ActiveSupport::Concern

  private

  # Checks if a specific sort criteria was requested
  #
  # @param field [Symbol, String] the field to check for
  # @return [Boolean] true if the field was requested as a sort criteria
  def sort_requested?(field)
    return false unless params[:sort].present?

    # Convert to array of [field, direction] pairs and check if field exists
    sort_fields.any? { |sort_field, _direction| sort_field == field.to_s }
  end

  # Returns the sort direction for a specific field
  #
  # @param field [Symbol, String] the field to get direction for
  # @return [Symbol] :asc or :desc
  # @raise [ArgumentError] if field wasn't requested for sorting
  def sort_direction(field)
    field = field.to_s
    sort_field = sort_fields.find { |f, _| f == field }

    if sort_field.nil?
      raise ArgumentError, "Field '#{field}' not present in sort parameter"
    end

    sort_field.last
  end

  # Applies requested sorts to a query
  #
  # @param query [ActiveRecord::Relation] the base query
  # @param allowed_fields [Array<Symbol>] list of fields that can be sorted
  # @return [ActiveRecord::Relation] query with sorts applied
  def apply_sort(query, allowed_fields: nil)
    return query unless params[:sort].present?

    # If no allowed_fields specified, allow any column in the model
    allowed_fields ||= query.column_names.map(&:to_sym)

    # Build order clause for each requested sort field and apply to query
    sort_fields.each do |field, direction|
      field = field.to_sym
      next unless allowed_fields.include?(field)
      query = query.order(field => direction)
    end

    query
  end

  # Parse sort parameter into array of [field, direction] pairs
  #
  # @return [Array<Array<String, Symbol>>] array of [field, direction] pairs
  def sort_fields
    @sort_fields ||= begin
      params[:sort].to_s.split(",").map do |field|
        if field.start_with?("-")
          [ field[1..], :desc ]
        else
          [ field, :asc ]
        end
      end
    end
  end
end
