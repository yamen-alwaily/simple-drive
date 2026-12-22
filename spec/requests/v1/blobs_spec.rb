require "rails_helper"
require "base64"
require "tmpdir"
require "digest"

RSpec.describe "V1::Blobs API", type: :request do
  let(:token) { "test-bearer-token" }
  let(:auth_headers) do
    {
      "Authorization" => "Bearer #{token}",
      "CONTENT_TYPE" => "application/json"
    }
  end
  let(:sample_data) { Base64.strict_encode64("Hello Simple Storage World!") }

  around do |example|
    Dir.mktmpdir do |tmpdir|
      @tmpdir = tmpdir
      saved_env = ENV.to_h.slice(
        "API_BEARER_TOKEN",
        "STORAGE_BACKEND",
        "LOCAL_STORAGE_PATH",
        "S3_ENDPOINT",
        "S3_BUCKET",
        "S3_REGION",
        "S3_ACCESS_KEY",
        "S3_SECRET_KEY"
      )

      ENV["API_BEARER_TOKEN"] = token
      ENV["STORAGE_BACKEND"] = "local"
      ENV["LOCAL_STORAGE_PATH"] = tmpdir
      example.run
    ensure
      %w[
        API_BEARER_TOKEN STORAGE_BACKEND LOCAL_STORAGE_PATH
        S3_ENDPOINT S3_BUCKET S3_REGION S3_ACCESS_KEY S3_SECRET_KEY
      ].each { |key| saved_env.key?(key) ? ENV[key] = saved_env[key] : ENV.delete(key) }
    end
  end

  describe "authentication" do
    it "rejects missing Authorization header with 401" do
      post "/v1/blobs",
           params: { id: "a", data: sample_data }.to_json,
           headers: { "CONTENT_TYPE" => "application/json" }

      expect(response).to have_http_status(:unauthorized)
    end

    it "rejects non-Bearer Authorization header with 401" do
      post "/v1/blobs",
           params: { id: "a", data: sample_data }.to_json,
           headers: { "Authorization" => "Basic #{token}", "CONTENT_TYPE" => "application/json" }

      expect(response).to have_http_status(:unauthorized)
    end

    it "rejects invalid Bearer token with 401" do
      get "/v1/blobs/any-id", headers: { "Authorization" => "Bearer wrong-token" }

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /v1/blobs and GET /v1/blobs/*id" do
    it "stores and retrieves a blob using decoded byte size and UTC ISO-8601 timestamp" do
      post "/v1/blobs",
           params: { id: "docs/2026/report.pdf", data: sample_data }.to_json,
           headers: auth_headers

      expect(response).to have_http_status(:created)
      created_body = response.parsed_body
      expect(created_body["id"]).to eq("docs/2026/report.pdf")
      expect(created_body["data"]).to eq(sample_data)
      expect(created_body["size"]).to eq("27")
      expect(created_body["created_at"]).to match(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\z/)

      get "/v1/blobs/docs/2026/report.pdf", headers: { "Authorization" => "Bearer #{token}" }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(created_body)
    end

    it "handles nested paths with compound file extensions" do
      nested_id = "nested/a/b/archive.tar.gz"
      post "/v1/blobs", params: { id: nested_id, data: sample_data }.to_json, headers: auth_headers
      expect(response).to have_http_status(:created)

      get "/v1/blobs/#{nested_id}", headers: { "Authorization" => "Bearer #{token}" }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["id"]).to eq(nested_id)
    end

    it "stores in separate blob_contents table when STORAGE_BACKEND=database" do
      ENV["STORAGE_BACKEND"] = "database"

      post "/v1/blobs", params: { id: "db-blob", data: sample_data }.to_json, headers: auth_headers
      expect(response).to have_http_status(:created)
      expect(BlobContent.find_by!(blob_id: "db-blob").data.b).to eq("Hello Simple Storage World!".b)

      get "/v1/blobs/db-blob", headers: { "Authorization" => "Bearer #{token}" }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"]).to eq(sample_data)
    end

    it "retrieves blobs from the backend recorded on the blob even after STORAGE_BACKEND changes" do
      ENV["STORAGE_BACKEND"] = "s3"
      ENV["S3_ENDPOINT"] = "http://127.0.0.1:9000"
      ENV["S3_BUCKET"] = "simple-drive"
      ENV["S3_REGION"] = "us-east-1"
      ENV["S3_ACCESS_KEY"] = "minioadmin"
      ENV["S3_SECRET_KEY"] = "minioadmin"

      blob_id = "s3/item.txt"
      object_url = "http://127.0.0.1:9000/simple-drive/#{Digest::SHA256.hexdigest(blob_id)}"
      raw_bytes = "Hello Simple Storage World!".b

      stub_request(:put, object_url).to_return(status: 200)
      stub_request(:get, object_url).to_return(status: 200, body: raw_bytes)

      post "/v1/blobs", params: { id: blob_id, data: sample_data }.to_json, headers: auth_headers
      expect(response).to have_http_status(:created)

      ENV["STORAGE_BACKEND"] = "local"

      get "/v1/blobs/#{blob_id}", headers: { "Authorization" => "Bearer #{token}" }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"]).to eq(sample_data)
    end

    it "returns 409 Conflict on duplicate id and keeps original blob intact" do
      other_data = Base64.strict_encode64("Different content")
      post "/v1/blobs", params: { id: "dup-id", data: sample_data }.to_json, headers: auth_headers
      expect(response).to have_http_status(:created)

      post "/v1/blobs", params: { id: "dup-id", data: other_data }.to_json, headers: auth_headers
      expect(response).to have_http_status(:conflict)

      get "/v1/blobs/dup-id", headers: { "Authorization" => "Bearer #{token}" }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"]).to eq(sample_data)
    end

    it "returns 422 for invalid or missing Base64 data" do
      [ "not-valid-base64!!!", "abc", "#{sample_data}\n", "", nil, 123 ].each do |bad_data|
        post "/v1/blobs",
             params: { id: "bad-#{SecureRandom.hex(4)}", data: bad_data }.to_json,
             headers: auth_headers

        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    it "returns 422 for invalid or missing id" do
      [ "", "   ", nil, 123 ].each do |bad_id|
        post "/v1/blobs",
             params: { id: bad_id, data: sample_data }.to_json,
             headers: auth_headers

        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    it "returns 404 when retrieving a non-existent blob" do
      get "/v1/blobs/does/not/exist.txt", headers: { "Authorization" => "Bearer #{token}" }

      expect(response).to have_http_status(:not_found)
    end
  end
end
