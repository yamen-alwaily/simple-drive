require "digest"

module Authenticatable
  extend ActiveSupport::Concern

  BEARER_PATTERN = /\ABearer (\S+)\z/

  private

  def authenticate_request!
    provided_token = extract_bearer_token
    expected_token = configured_bearer_token

    unless valid_token?(provided_token, expected_token)
      render json: { error: "Unauthorized" }, status: :unauthorized
    end
  end

  def extract_bearer_token
    header = request.headers["Authorization"].to_s
    match = BEARER_PATTERN.match(header)
    match && match[1]
  end

  def configured_bearer_token
    ENV.fetch("API_BEARER_TOKEN") { Rails.env.production? ? nil : "dev-secret-token" }
  end

  def valid_token?(provided, expected)
    return false if provided.blank? || expected.blank?

    # Hash both inputs first so secure_compare always operates on equal-length digests.
    provided_digest = Digest::SHA256.hexdigest(provided)
    expected_digest = Digest::SHA256.hexdigest(expected)
    ActiveSupport::SecurityUtils.secure_compare(provided_digest, expected_digest)
  end
end
