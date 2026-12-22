require "rails_helper"
require "digest"

RSpec.describe Storage::FtpAdapter do
  let(:ftp_double) { instance_double(Net::FTP) }
  let(:adapter) do
    described_class.new(
      host: "127.0.0.1",
      port: "21",
      user: "ftpuser",
      password: "ftppass",
      base_dir: "/blobs/v1"
    )
  end

  let(:blob_id) { "archives/backup.tar.gz" }
  let(:filename) { Digest::SHA256.hexdigest(blob_id) }

  before do
    allow(Net::FTP).to receive(:new).and_return(ftp_double)
    allow(ftp_double).to receive(:open_timeout=)
    allow(ftp_double).to receive(:read_timeout=)
    allow(ftp_double).to receive(:connect).with("127.0.0.1", 21)
    allow(ftp_double).to receive(:login).with("ftpuser", "ftppass")
    allow(ftp_double).to receive(:passive=).with(true)
    allow(ftp_double).to receive(:binary=).with(true)
    allow(ftp_double).to receive(:chdir)
    allow(ftp_double).to receive(:close)
  end

  it "stores binary data in passive binary mode using SHA-256 filename" do
    payload = "\x00FTP\xFF".b
    captured = nil

    allow(ftp_double).to receive(:storbinary) do |cmd, io, _blocksize|
      expect(cmd).to eq("STOR #{filename}")
      captured = io.read.b
    end

    adapter.store(blob_id, payload)

    expect(captured).to eq(payload)
    expect(ftp_double).to have_received(:passive=).with(true)
    expect(ftp_double).to have_received(:binary=).with(true)
    expect(ftp_double).to have_received(:close)
  end

  it "creates missing remote base directories before storing" do
    allow(ftp_double).to receive(:chdir).with("/")
    calls = 0
    allow(ftp_double).to receive(:chdir).with("blobs") do
      calls += 1
      raise Net::FTPPermError, "550 No such directory" if calls == 1
    end
    allow(ftp_double).to receive(:mkdir).with("blobs")
    allow(ftp_double).to receive(:chdir).with("v1")
    allow(ftp_double).to receive(:storbinary)

    adapter.store(blob_id, "abc".b)
    expect(ftp_double).to have_received(:mkdir).with("blobs")
  end

  it "retrieves binary chunks using retrbinary" do
    allow(ftp_double).to receive(:retrbinary) do |cmd, _blocksize, &block|
      expect(cmd).to eq("RETR #{filename}")
      block.call("\x00part1".b)
      block.call("part2\xFF".b)
    end

    result = adapter.retrieve(blob_id)
    expect(result).to eq("\x00part1part2\xFF".b)
    expect(result.encoding).to eq(Encoding::ASCII_8BIT)
    expect(ftp_double).to have_received(:close)
  end

  it "maps FTP 550 errors on retrieve to NotFoundError" do
    allow(ftp_double).to receive(:retrbinary).and_raise(Net::FTPPermError.new("550 File not found"))

    expect { adapter.retrieve(blob_id) }.to raise_error(Storage::NotFoundError)
  end

  it "maps connection errors to StorageError" do
    allow(ftp_double).to receive(:connect).and_raise(Errno::ECONNREFUSED)

    expect { adapter.store(blob_id, "abc".b) }.to raise_error(Storage::StorageError, /FTP write failed/)
  end

  it "raises ConfigurationError when host or user is missing" do
    expect { described_class.new(host: "", user: "ftpuser") }.to raise_error(
      Storage::ConfigurationError,
      /FTP_HOST/
    )
  end
end
