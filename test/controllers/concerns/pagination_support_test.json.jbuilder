# NB: Using / to force use of partials in app/views.
# (Without it, it'd look for 'pagination_support_test/test/_pagination')
json.paginated @items, partial: "/users/user", as: :user
