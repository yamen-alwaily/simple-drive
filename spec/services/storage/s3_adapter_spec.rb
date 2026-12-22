require "rails_helper"
require "digest"

RSpec.describe Storage::S3Adapter do
  let(:adapter) do
    described_class.new(
      endpoint: "http://127.0.0.1:9000",
      bucket: "simple-drive",
      region: "us-east-1",
      access_key: "minioadmin",
      secret_key: "minioadmin"
    )
  end

  let(:blob_id) { "docs/2026/report.pdf" }
  let(:object_url) { "http://127.0.0.1:9000/simple-drive/#{Digest::SHA256.hexdigest(blob_id)}" }
  let(:payload) { "\x00Hello S3\xFF".b }

  it "sends a SigV4-signed PUT request with raw binary payload" do
    stub = stub_request(:put, object_url)
      .with do |req|
        req.body.b == payload &&
          req.headers["Content-Type"] == "application/octet-stream" &&
          req.headers["X-Amz-Content-Sha256"] == Digest::SHA256.hexdigest(payload) &&
          req.headers["X-Amz-Date"] =~ /\A\d{8}T\d{6}Z\z/ &&
          req.headers["Authorization"] =~ /\AAWS4-HMAC-SHA256 Credential=minioadmin\/\d{8}\/us-east-1\/s3\/aws4_request,/
      end
      .to_return(status: 200)

    adapter.store(blob_id, payload)
    expect(stub).to have_been_requested
  end

  it "sends a SigV4-signed GET request and returns binary bytes" do
    stub = stub_request(:get, object_url)
      .with do |req|
        req.headers["X-Amz-Content-Sha256"] == Digest::SHA256.hexdigest("") &&
          req.headers["Authorization"] =~ /\AAWS4-HMAC-SHA256 /
      end
      .to_return(status: 200, body: payload)

    result = adapter.retrieve(blob_id)
    expect(stub).to have_been_requested
    expect(result).to eq(payload)
    expect(result.encoding).to eq(Encoding::ASCII_8BIT)
  end

  it "raises NotFoundError on HTTP 404" do
    stub_request(:get, object_url).to_return(status: 404)

    expect { adapter.retrieve(blob_id) }.to raise_error(Storage::NotFoundError)
  end

  it "raises StorageError on HTTP 500" do
    stub_request(:put, object_url).to_return(status: 500, body: "InternalError")

    expect { adapter.store(blob_id, payload) }.to raise_error(Storage::StorageError, /HTTP 500/)
  end

  it "raises StorageError on network timeout" do
    stub_request(:get, object_url).to_timeout

    expect { adapter.retrieve(blob_id) }.to raise_error(Storage::StorageError, /S3 request failed/)
  end

  it "raises ConfigurationError when required config is missing" do
    expect do
      described_class.new(endpoint: nil, bucket: "b", region: "us-east-1", access_key: "k", secret_key: "s")
    end.to raise_error(Storage::ConfigurationError, /S3_ENDPOINT/)
  end
end
