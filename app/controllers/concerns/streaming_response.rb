module StreamingResponse
  extend ActiveSupport::Concern

  included do
    include ActionController::Live
  end

  def send_json(data, event: "data")
    response.stream.write(format_sse(event:, data: data.to_json))
  end

  def send_error(message)
    send_json({ error: message }, event: "error")
  end

  def set_streaming_headers
    # Set headers for streaming response; these indicate to proxies that
    # the response is a streaming event source and should not be cached
    # or buffered.
    response.headers["Content-Type"] = "text/event-stream"
    response.headers["Cache-Control"] = "no-cache"
    response.headers["Connection"] = "keep-alive"

    # TODO: figure out how to disable compression, even if client asks for it.
  end

  private

  def format_sse(event:, data:)
    "event: #{event}\ndata: #{data}\n\n"
  end
end
