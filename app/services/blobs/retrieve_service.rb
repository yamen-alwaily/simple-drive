require "base64"

module Blobs
  class RetrieveService
    def self.call(id:)
      new(id: id).call
    end

    def initialize(id:)
      @id = id
    end

    def call
      blob = Blob.find_by(id: @id)
      raise ActiveRecord::RecordNotFound, "Blob not found" unless blob

      raw_bytes = Storage::Factory.build(blob.storage_backend).retrieve(blob.id)
      [ blob, Base64.strict_encode64(raw_bytes) ]
    end
  end
end
