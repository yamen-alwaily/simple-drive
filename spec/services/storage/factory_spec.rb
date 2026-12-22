require "rails_helper"

RSpec.describe Storage::Factory do
  around do |example|
    original = ENV.to_h.slice(
      "STORAGE_BACKEND",
      "LOCAL_STORAGE_PATH",
      "S3_ENDPOINT",
      "S3_BUCKET",
      "S3_REGION",
      "S3_ACCESS_KEY",
      "S3_SECRET_KEY",
      "FTP_HOST",
      "FTP_PORT",
      "FTP_USER",
      "FTP_PASSWORD",
      "FTP_BASE_DIR"
    )
    example.run
  ensure
    %w[
      STORAGE_BACKEND LOCAL_STORAGE_PATH
      S3_ENDPOINT S3_BUCKET S3_REGION S3_ACCESS_KEY S3_SECRET_KEY
      FTP_HOST FTP_PORT FTP_USER FTP_PASSWORD FTP_BASE_DIR
    ].each { |key| original.key?(key) ? ENV[key] = original[key] : ENV.delete(key) }
  end

  it "defaults to LocalAdapter when STORAGE_BACKEND is unset" do
    ENV.delete("STORAGE_BACKEND")

    expect(described_class.current_backend_name).to eq("local")
    expect(described_class.build).to be_a(Storage::LocalAdapter)
  end

  it "builds DatabaseAdapter for database backend" do
    expect(described_class.build("database")).to be_a(Storage::DatabaseAdapter)
  end

  it "builds S3Adapter for s3 backend (case-insensitive)" do
    ENV["S3_ENDPOINT"] = "http://127.0.0.1:9000"
    ENV["S3_BUCKET"] = "simple-drive"
    ENV["S3_REGION"] = "us-east-1"
    ENV["S3_ACCESS_KEY"] = "minioadmin"
    ENV["S3_SECRET_KEY"] = "minioadmin"

    expect(described_class.build("S3")).to be_a(Storage::S3Adapter)
  end

  it "builds FtpAdapter for ftp backend" do
    ENV["FTP_HOST"] = "127.0.0.1"
    ENV["FTP_PORT"] = "21"
    ENV["FTP_USER"] = "ftpuser"
    ENV["FTP_PASSWORD"] = "ftppass"

    expect(described_class.build("ftp")).to be_a(Storage::FtpAdapter)
  end

  it "raises ConfigurationError for unsupported backend names" do
    expect { described_class.build("glacier") }.to raise_error(
      Storage::ConfigurationError,
      /Unsupported storage backend/
    )
  end
end
