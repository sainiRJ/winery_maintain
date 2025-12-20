class ApplicationController < ActionController::API
  # To use jbuilder templates to render JSON responses
  include ActionController::ImplicitRender

  include ErrorHandling
  include JwtAuthentication
  include SortSupport
  include PaginationSupport
  include TimezoneHelper
end
