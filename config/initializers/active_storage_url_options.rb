Rails.application.config.to_prepare do
  ActiveStorage::Current.url_options = Rails.application.config.active_storage.default_url_options
end
