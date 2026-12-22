require "rails_helper"

RSpec.describe Blob, type: :model do
  it "validates required attributes and uniqueness of id" do
    existing = described_class.create!(id: "docs/a.txt", size: 12, storage_backend: "local")
    expect(existing).to be_valid

    duplicate = described_class.new(id: "docs/a.txt", size: 5, storage_backend: "local")
    expect(duplicate).not_to be_valid
    expect(duplicate.errors.of_kind?(:id, :taken)).to be(true)

    expect(described_class.new(id: "", size: 0, storage_backend: "local")).not_to be_valid
    expect(described_class.new(id: "b", size: -1, storage_backend: "local")).not_to be_valid
    expect(described_class.new(id: "c", size: 1.5, storage_backend: "local")).not_to be_valid
    expect(described_class.new(id: "d", size: 1, storage_backend: "")).not_to be_valid
  end

  it "never stores a data column on the blobs metadata table" do
    expect(described_class.column_names).not_to include("data")
  end

  it "serializes size as a string and created_at as UTC ISO-8601 with trailing Z" do
    created_time = Time.utc(2023, 1, 22, 21, 37, 55)
    blob = described_class.create!(
      id: "any_valid_string",
      size: 27,
      storage_backend: "s3",
      created_at: created_time,
      updated_at: created_time
    )

    expect(blob.as_api_json("SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh")).to eq(
      id: "any_valid_string",
      data: "SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh",
      size: "27",
      created_at: "2023-01-22T21:37:55Z"
    )
  end
end
