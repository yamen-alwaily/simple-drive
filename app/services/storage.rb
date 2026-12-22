module Storage
  class Error < StandardError; end
  class NotFoundError < Error; end
  class StorageError < Error; end
  class ConfigurationError < Error; end
end
