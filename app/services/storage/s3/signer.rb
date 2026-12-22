require "digest"
require "openssl"
require "time"
require "uri"

module Storage
  module S3
    class Signer
      ALGORITHM = "AWS4-HMAC-SHA256"
      TERMINATOR = "aws4_request"
      UNRESERVED_BYTES = (
        ("A".."Z").to_a + ("a".."z").to_a + ("0".."9").to_a + [ "-", ".", "_", "~" ]
      ).map(&:ord).freeze
      SLASH_BYTE = "/".ord

      def self.uri_encode(value, encode_slash: true)
        value.to_s.b.bytes.map do |byte|
          if UNRESERVED_BYTES.include?(byte) || (!encode_slash && byte == SLASH_BYTE)
            byte.chr
          else
            format("%%%02X", byte)
          end
        end.join
      end

      def self.host_header(uri)
        default_port = (uri.scheme == "https" && uri.port == 443) || (uri.scheme == "http" && uri.port == 80)
        default_port ? uri.host : "#{uri.host}:#{uri.port}"
      end

      def initialize(access_key_id:, secret_access_key:, region:, service: "s3")
        @access_key_id = access_key_id
        @secret_access_key = secret_access_key
        @region = region
        @service = service
      end

      def sign(method:, uri:, headers: {}, payload: "".b, now: Time.now.utc)
        utc_now = now.utc
        amz_date = utc_now.strftime("%Y%m%dT%H%M%SZ")
        date_stamp = utc_now.strftime("%Y%m%d")
        payload_hash = Digest::SHA256.hexdigest(payload.b)

        request_headers = headers.transform_keys(&:to_s).merge(
          "Host" => self.class.host_header(uri),
          "x-amz-date" => amz_date,
          "x-amz-content-sha256" => payload_hash
        )

        normalized_path = normalize_uri_path(uri.path)
        canonical_req = canonical_request(
          method: method,
          path: normalized_path,
          query: uri.query,
          headers: request_headers,
          payload_hash: payload_hash
        )

        credential_scope = "#{date_stamp}/#{@region}/#{@service}/#{TERMINATOR}"
        str_to_sign = string_to_sign(
          amz_date: amz_date,
          credential_scope: credential_scope,
          canonical_request: canonical_req
        )
        signature = OpenSSL::HMAC.hexdigest("SHA256", signing_key(date_stamp: date_stamp), str_to_sign)
        signed_headers = sorted_header_keys(request_headers).join(";")

        authorization = "#{ALGORITHM} Credential=#{@access_key_id}/#{credential_scope}, " \
                        "SignedHeaders=#{signed_headers}, Signature=#{signature}"

        request_headers.merge("Authorization" => authorization)
      end

      def canonical_request(method:, path:, query: nil, headers:, payload_hash:)
        normalized_headers = normalize_headers(headers)
        sorted_keys = normalized_headers.keys.sort

        canonical_headers = sorted_keys.map { |key| "#{key}:#{normalized_headers[key]}\n" }.join
        signed_headers = sorted_keys.join(";")

        [
          method.to_s.upcase,
          canonical_uri(path),
          canonical_query_string(query),
          canonical_headers,
          signed_headers,
          payload_hash
        ].join("\n")
      end

      def string_to_sign(amz_date:, credential_scope:, canonical_request:)
        [
          ALGORITHM,
          amz_date,
          credential_scope,
          Digest::SHA256.hexdigest(canonical_request)
        ].join("\n")
      end

      def signing_key(date_stamp:)
        k_date = hmac("AWS4#{@secret_access_key}", date_stamp)
        k_region = hmac(k_date, @region)
        k_service = hmac(k_region, @service)
        hmac(k_service, TERMINATOR)
      end

      private

      def hmac(key, data)
        OpenSSL::HMAC.digest("SHA256", key, data)
      end

      def normalize_headers(headers)
        headers.each_with_object({}) do |(key, value), acc|
          acc[key.to_s.strip.downcase] = value.to_s.strip.gsub(/[ \t]+/, " ")
        end
      end

      def sorted_header_keys(headers)
        normalize_headers(headers).keys.sort
      end

      def normalize_uri_path(path)
        return "/" if path.nil? || path.empty?

        path.split("/", -1).map { |segment| URI::DEFAULT_PARSER.unescape(segment) }.join("/")
      end

      def canonical_uri(path)
        return "/" if path.nil? || path.empty?

        self.class.uri_encode(path, encode_slash: false)
      end

      def canonical_query_string(query)
        return "" if query.nil? || query.empty?

        query.split("&").map do |pair|
          key, value = pair.split("=", 2)
          encoded_key = self.class.uri_encode(URI::DEFAULT_PARSER.unescape(key.to_s), encode_slash: true)
          encoded_value = self.class.uri_encode(URI::DEFAULT_PARSER.unescape(value.to_s), encode_slash: true)
          [ encoded_key, encoded_value ]
        end.sort.map { |k, v| "#{k}=#{v}" }.join("&")
      end
    end
  end
end
