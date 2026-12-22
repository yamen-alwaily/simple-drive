require "rails_helper"

RSpec.describe Storage::DatabaseAdapter do
  subject(:adapter) { described_class.new }

  it "stores and retrieves binary payloads in the separate blob_contents table" do
    payload = "\x00\xFFHello DB\x80".b
    adapter.store("db/binary.bin", payload)

    expect(Blob.column_names).not_to include("data")
    expect(Blob.exists?(id: "db/binary.bin")).to be(false)
    expect(BlobContent.find_by!(blob_id: "db/binary.bin").data.b).to eq(payload)
    expect(adapter.retrieve("db/binary.bin")).to eq(payload)
  end

  it "supports whitespace-only binary payloads" do
    payload = "   ".b
    adapter.store("db/spaces.txt", payload)

    expect(adapter.retrieve("db/spaces.txt")).to eq(payload)
  end

  it "raises NotFoundError when content row is missing" do
    expect { adapter.retrieve("db/missing.bin") }.to raise_error(Storage::NotFoundError)
  end
end
