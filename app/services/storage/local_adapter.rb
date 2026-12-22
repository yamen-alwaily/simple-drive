require "fileutils"
require "tempfile"

module Storage
  class LocalAdapter < Base
    def initialize(base_path: default_base_path)
      @base_path = File.expand_path(base_path)
    end

    def store(id, data)
      FileUtils.mkdir_p(@base_path)
      destination = resolve_path(id)
      tmp = Tempfile.new(".blob-", @base_path, binmode: true)

      begin
        tmp.write(data.b)
        tmp.flush
        tmp.fsync
        tmp.close
        File.rename(tmp.path, destination)
      ensure
        tmp.close! if tmp && !tmp.closed?
      end
    rescue SystemCallError => e
      raise StorageError, "Local storage write failed: #{e.message}"
    end

    def retrieve(id)
      File.binread(resolve_path(id))
    rescue Errno::ENOENT
      raise NotFoundError, "Blob not found in local storage"
    rescue SystemCallError => e
      raise StorageError, "Local storage read failed: #{e.message}"
    end

    private

    def default_base_path
      ENV.fetch("LOCAL_STORAGE_PATH") { Rails.root.join("storage", "local_blobs").to_s }
    end

    def resolve_path(id)
      candidate = File.expand_path(digest_key(id), @base_path)
      prefix = @base_path.end_with?(File::SEPARATOR) ? @base_path : "#{@base_path}#{File::SEPARATOR}"

      unless candidate.start_with?(prefix)
        raise StorageError, "Resolved storage path escapes base directory"
      end

      candidate
    end
  end
end
