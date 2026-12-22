require "rails_helper"
require "tmpdir"
require "digest"

RSpec.describe Storage::LocalAdapter do
  around do |example|
    Dir.mktmpdir do |dir|
      @tmpdir = dir
      example.run
    end
  end

  it "creates the storage directory automatically and round-trips raw binary bytes" do
    storage_dir = File.join(@tmpdir, "nested", "blobs")
    adapter = described_class.new(base_path: storage_dir)
    payload = "\x00\x01\x02Hello\xFE\xFF".b

    adapter.store("docs/2026/sample.bin", payload)

    expect(Dir.exist?(storage_dir)).to be(true)
    retrieved = adapter.retrieve("docs/2026/sample.bin")
    expect(retrieved).to eq(payload)
    expect(retrieved.encoding).to eq(Encoding::ASCII_8BIT)
  end

  it "prevents path traversal by hashing the id to a SHA-256 filename" do
    storage_dir = File.join(@tmpdir, "blobs")
    adapter = described_class.new(base_path: storage_dir)
    traversal_id = "../../evil/passwd"
    payload = "contained".b

    adapter.store(traversal_id, payload)

    expected_file = File.join(storage_dir, Digest::SHA256.hexdigest(traversal_id))
    expect(File.exist?(expected_file)).to be(true)
    expect(File.exist?(File.expand_path(traversal_id, storage_dir))).to be(false)
    expect(adapter.retrieve(traversal_id)).to eq(payload)
  end

  it "raises NotFoundError when blob does not exist" do
    adapter = described_class.new(base_path: @tmpdir)

    expect { adapter.retrieve("missing.txt") }.to raise_error(Storage::NotFoundError)
  end
end
