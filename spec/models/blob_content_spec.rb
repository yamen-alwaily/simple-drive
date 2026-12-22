require "rails_helper"

RSpec.describe BlobContent, type: :model do
  it "validates presence and uniqueness of blob_id" do
    record = described_class.create!(blob_id: "obj-1", data: "abc".b)
    expect(record).to be_valid

    duplicate = described_class.new(blob_id: "obj-1", data: "xyz".b)
    expect(duplicate).not_to be_valid
    expect(duplicate.errors.of_kind?(:blob_id, :taken)).to be(true)

    expect(described_class.new(blob_id: "", data: "abc".b)).not_to be_valid
  end

  it "rejects nil data but accepts empty, whitespace-only, and binary data" do
    expect(described_class.new(blob_id: "nil-data", data: nil)).not_to be_valid
    expect(described_class.new(blob_id: "empty-data", data: "".b)).to be_valid
    expect(described_class.new(blob_id: "space-data", data: "   ".b)).to be_valid
    expect(described_class.new(blob_id: "bin-data", data: "\x00\xFF".b)).to be_valid
  end
end
