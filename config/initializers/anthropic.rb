Anthropic.configure do |config|
  if Rails.env.test?
    config.access_token = "dummy"
  else
    config.access_token = ENV.fetch("ANTHROPIC_API_KEY")
  end
end

# Store separate API keys for different services
Rails.application.config.anthropic_api_keys = {
  chat: ENV.fetch("ANTHROPIC_API_KEY_CHAT", ENV["ANTHROPIC_API_KEY"]),
  assessment: ENV.fetch("ANTHROPIC_API_KEY_ASSESSMENT", ENV["ANTHROPIC_API_KEY"])
}