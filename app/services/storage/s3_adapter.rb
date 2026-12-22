require "net/http"
require "openssl"
require "uri"

module Storage
  class S3Adapter < Base
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30
    WRITE_TIMEOUT = 30

    def initialize(
      endpoint: ENV["S3_ENDPOINT"],
      bucket: ENV["S3_BUCKET"],
      region: ENV.fetch("S3_REGION", "us-east-1"),
      access_key: ENV["S3_ACCESS_KEY"],
      secret_key: ENV["S3_SECRET_KEY"]
    )
      @endpoint = require_config!("S3_ENDPOINT", endpoint)
      @bucket = require_config!("S3_BUCKET", bucket)
      @region = require_config!("S3_REGION", region)
      @access_key = require_config!("S3_ACCESS_KEY", access_key)
      @secret_key = require_config!("S3_SECRET_KEY", secret_key)

      @signer = S3::Signer.new(
        access_key_id: @access_key,
        secret_access_key: @secret_key,
        region: @region,
        service: "s3"
      )
    end

    def store(id, data)
      payload = data.b
      uri = object_uri(id)
      headers = @signer.sign(
        method: "PUT",
        uri: uri,
        headers: {
          "Content-Type" => "application/octet-stream",
          "Content-Length" => payload.bytesize.to_s
        },
        payload: payload
      )

      request = Net::HTTP::Put.new(uri.request_uri)
      headers.each { |key, value| request[key] = value }
      request.body = payload

      response = perform_request(uri, request)
      return if response.is_a?(Net::HTTPSuccess)

      raise StorageError, "S3 PUT failed with HTTP #{response.code}: #{response.body}"
    end

    def retrieve(id)
      uri = object_uri(id)
      headers = @signer.sign(method: "GET", uri: uri)

      request = Net::HTTP::Get.new(uri.request_uri)
      headers.each { |key, value| request[key] = value }

      response = perform_request(uri, request)

      case response
      when Net::HTTPSuccess
        (response.body || "").b
      when Net::HTTPNotFound
        raise NotFoundError, "Blob not found in S3 storage"
      else
        raise StorageError, "S3 GET failed with HTTP #{response.code}: #{response.body}"
      end
    end

    private

    def object_uri(id)
      base = @endpoint.sub(%r{/+\z}, "")
      encoded_bucket = S3::Signer.uri_encode(@bucket, encode_slash: true)
      encoded_key = S3::Signer.uri_encode(digest_key(id), encode_slash: true)

      URI.parse("#{base}/#{encoded_bucket}/#{encoded_key}")
    rescue URI::InvalidURIError => e
      raise ConfigurationError, "Invalid S3 endpoint URI: #{e.message}"
    end

    def perform_request(uri, request)
      Net::HTTP.start(
        uri.host,
        uri.port,
        use_ssl: uri.scheme == "https",
        open_timeout: OPEN_TIMEOUT,
        read_timeout: READ_TIMEOUT,
        write_timeout: WRITE_TIMEOUT
      ) do |http|
        http.request(request)
      end
    rescue SocketError, SystemCallError, Timeout::Error, Net::HTTPError, OpenSSL::SSL::SSLError => e
      raise StorageError, "S3 request failed: #{e.message}"
    end

    def require_config!(name, value)
      stripped = value.to_s.strip
      raise ConfigurationError, "Missing required S3 configuration: #{name}" if stripped.empty?

      stripped
    end
  end
end
