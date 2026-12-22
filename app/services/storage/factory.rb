module Storage
  class Factory
    BACKENDS = {
      "local" => "Storage::LocalAdapter",
      "database" => "Storage::DatabaseAdapter",
      "s3" => "Storage::S3Adapter",
      "ftp" => "Storage::FtpAdapter"
    }.freeze

    def self.current_backend_name
      ENV.fetch("STORAGE_BACKEND", "local").to_s.strip.downcase
    end

    def self.build(backend_name = current_backend_name)
      normalized = backend_name.to_s.strip.downcase
      adapter_class_name = BACKENDS[normalized]

      unless adapter_class_name
        raise ConfigurationError, "Unsupported storage backend: #{backend_name.inspect}"
      end

      adapter_class_name.constantize.new
    end
  end
end
