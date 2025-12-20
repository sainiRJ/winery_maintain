class DummyLlmService
  class Error < StandardError; end

  LOREM_IPSUM = "Lorem ipsum dolor sit amet, consectetur adipiscing elit. Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat."

  def initialize
    # No client needed for dummy version
  end

  def send_message(history:, system: nil, allowed_tools: [])
    raise Error, "Block required" unless block_given?

    # "Think" time
    sleep(1)

    # Stream each word with a small delay
    LOREM_IPSUM.split(" ").each do |word|
      sleep(0.05) # Add delay to simulate streaming
      yield "#{word} ", nil, nil, false
    end

    yield nil, LOREM_IPSUM, nil, true
  end
end
