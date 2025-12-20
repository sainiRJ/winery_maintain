module ResponseTestHelper
  # Asserts that response contains a single specific error message.
  #
  # @example
  #   post cards_url, params: { type: "InvalidType" }
  #   assert_error "Unsupported card type: InvalidType"
  #
  # @param message [String] expected error message
  def assert_response_error(message)
    errors = response.parsed_body["errors"]
    assert_kind_of Array, errors,
      "Expected response to have an 'errors' array"

    assert_equal 1, errors.length,
      "Expected exactly one error, got #{errors.length}"
    assert_equal message, errors.first,
      "Error message mismatch"
  end

  # Asserts that response contains one or more specific error messages.
  # Order of messages matters.
  #
  # @example
  #   post cards_url, params: invalid_params
  #   assert_response_errors [
  #     "Title can't be blank",
  #     "Description is too short"
  #   ]
  #
  # @param messages [Array<String>] expected error messages
  def assert_response_errors(messages)
    errors = response.parsed_body["errors"]
    assert_kind_of Array, errors,
      "Expected response to have an 'errors' array"

    assert_equal messages, errors,
      "Error messages mismatch"
  end

  # Asserts that response contains at least one error matching pattern.
  #
  # @example
  #   post cards_url, params: invalid_params
  #   assert_any_response_error_matching(/cannot be longer than \d+ characters/)
  #
  # @param pattern [Regexp] pattern to match against error messages
  def assert_any_response_error_matching(pattern)
    errors = response.parsed_body["errors"]
    assert_kind_of Array, errors,
      "Expected response to have an 'errors' array"

    matching = errors.any? { |msg| pattern.match?(msg) }
    assert matching,
      "Expected an error matching #{pattern.inspect}, got: #{errors}"
  end
end
