require "net/ftp"
require "stringio"

module Storage
  class FtpAdapter < Base
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30

    def initialize(
      host: ENV["FTP_HOST"],
      port: ENV.fetch("FTP_PORT", "21"),
      user: ENV["FTP_USER"],
      password: ENV.fetch("FTP_PASSWORD", ""),
      base_dir: ENV.fetch("FTP_BASE_DIR", "/blobs")
    )
      @host = require_config!("FTP_HOST", host)
      @port = Integer(port)
      @user = require_config!("FTP_USER", user)
      @password = password.to_s
      @base_dir = base_dir.to_s.strip
    rescue ArgumentError
      raise ConfigurationError, "Invalid FTP_PORT: #{port.inspect}"
    end

    def store(id, data)
      with_connection do |ftp|
        filename = digest_key(id)
        ftp.storbinary("STOR #{filename}", StringIO.new(data.b), Net::FTP::DEFAULT_BLOCKSIZE)
      end
    rescue Net::FTPError, SocketError, SystemCallError, Timeout::Error => e
      raise StorageError, "FTP write failed: #{e.message}"
    end

    def retrieve(id)
      buffer = StringIO.new(String.new(encoding: Encoding::BINARY))

      with_connection do |ftp|
        filename = digest_key(id)
        ftp.retrbinary("RETR #{filename}", Net::FTP::DEFAULT_BLOCKSIZE) do |chunk|
          buffer.write(chunk.b)
        end
      end

      buffer.string.b
    rescue Net::FTPPermError => e
      raise NotFoundError, "Blob not found in FTP storage" if e.message.start_with?("550")

      raise StorageError, "FTP read failed: #{e.message}"
    rescue Net::FTPError, SocketError, SystemCallError, Timeout::Error => e
      raise StorageError, "FTP read failed: #{e.message}"
    end

    private

    def with_connection
      ftp = Net::FTP.new
      ftp.open_timeout = OPEN_TIMEOUT
      ftp.read_timeout = READ_TIMEOUT
      ftp.connect(@host, @port)
      ftp.login(@user, @password)
      ftp.passive = true
      ftp.binary = true
      ensure_directory(ftp, @base_dir)
      yield ftp
    ensure
      ftp&.close
    end

    def ensure_directory(ftp, dir)
      return if dir.empty?

      ftp.chdir("/") if dir.start_with?("/")

      dir.split("/").reject(&:empty?).each do |segment|
        begin
          ftp.chdir(segment)
        rescue Net::FTPPermError
          ftp.mkdir(segment)
          ftp.chdir(segment)
        end
      end
    end

    def require_config!(name, value)
      stripped = value.to_s.strip
      raise ConfigurationError, "Missing required FTP configuration: #{name}" if stripped.empty?

      stripped
    end
  end
end
