module Storage
  class DatabaseAdapter < Base
    def store(id, data)
      record = BlobContent.find_or_initialize_by(blob_id: id)
      record.data = data.b
      record.save!
    rescue ActiveRecord::ActiveRecordError => e
      raise StorageError, "Database storage write failed: #{e.message}"
    end

    def retrieve(id)
      record = BlobContent.find_by(blob_id: id)
      raise NotFoundError, "Blob not found in database storage" unless record

      record.data.b
    rescue ActiveRecord::ActiveRecordError => e
      raise StorageError, "Database storage read failed: #{e.message}"
    end
  end
end
