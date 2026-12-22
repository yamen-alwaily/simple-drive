require "rails_helper"

RSpec.describe Storage::S3::Signer do
  subject(:signer) do
    described_class.new(
      access_key_id: "AKIAEXAMPLEKEY",
      secret_access_key: "SECRETEXAMPLEKEY",
      region: "us-east-1",
      service: "s3"
    )
  end

  let(:fixed_time) { Time.utc(2026, 12, 22, 8, 0, 0) }

  it "builds canonical request, string-to-sign, and Authorization header deterministically" do
    uri = URI.parse("http://127.0.0.1:9000/simple-drive/object-key")
    payload = "Hello Simple Storage World!".b
    payload_hash = Digest::SHA256.hexdigest(payload)

    headers = signer.sign(
      method: "PUT",
      uri: uri,
      headers: { "Content-Type" => "application/octet-stream" },
      payload: payload,
      now: fixed_time
    )

    expect(headers["Host"]).to eq("127.0.0.1:9000")
    expect(headers["x-amz-date"]).to eq("20261222T080000Z")
    expect(headers["x-amz-content-sha256"]).to eq(payload_hash)

    expected_canonical = [
      "PUT",
      "/simple-drive/object-key",
      "",
      "content-type:application/octet-stream",
      "host:127.0.0.1:9000",
      "x-amz-content-sha256:#{payload_hash}",
      "x-amz-date:20261222T080000Z",
      "",
      "content-type;host;x-amz-content-sha256;x-amz-date",
      payload_hash
    ].join("\n")

    expected_scope = "20261222/us-east-1/s3/aws4_request"
    expected_sts = [
      "AWS4-HMAC-SHA256",
      "20261222T080000Z",
      expected_scope,
      Digest::SHA256.hexdigest(expected_canonical)
    ].join("\n")

    expect(signer.canonical_request(
      method: "PUT",
      path: "/simple-drive/object-key",
      headers: headers.except("Authorization"),
      payload_hash: payload_hash
    )).to eq(expected_canonical)

    expect(signer.string_to_sign(
      amz_date: "20261222T080000Z",
      credential_scope: expected_scope,
      canonical_request: expected_canonical
    )).to eq(expected_sts)

    expected_signature = OpenSSL::HMAC.hexdigest(
      "SHA256",
      signer.signing_key(date_stamp: "20261222"),
      expected_sts
    )

    expect(headers["Authorization"]).to eq(
      "AWS4-HMAC-SHA256 Credential=AKIAEXAMPLEKEY/#{expected_scope}, " \
      "SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date, " \
      "Signature=#{expected_signature}"
    )
  end

  it "omits default ports (443 for https, 80 for http) from Host header" do
    https_uri = URI.parse("https://s3.amazonaws.com/my-bucket/key")
    http_uri = URI.parse("http://storage.local/my-bucket/key")

    expect(described_class.host_header(https_uri)).to eq("s3.amazonaws.com")
    expect(described_class.host_header(http_uri)).to eq("storage.local")
  end

  it "RFC 3986 encodes special characters in URI path and query string without double-encoding" do
    uri = URI.parse("http://127.0.0.1:9000/my%20bucket/folder/hello+world.txt?b=2&a=1%20x")
    empty_hash = Digest::SHA256.hexdigest("")

    headers = signer.sign(method: "GET", uri: uri, now: fixed_time)
    canonical = signer.canonical_request(
      method: "GET",
      path: "/my bucket/folder/hello+world.txt",
      query: "b=2&a=1%20x",
      headers: headers.except("Authorization"),
      payload_hash: empty_hash
    )

    lines = canonical.split("\n")
    expect(lines[1]).to eq("/my%20bucket/folder/hello%2Bworld.txt")
    expect(lines[2]).to eq("a=1%20x&b=2")
    expect(headers["Authorization"]).to start_with("AWS4-HMAC-SHA256 Credential=AKIAEXAMPLEKEY/20261222/us-east-1/s3/aws4_request,")
  end
end
