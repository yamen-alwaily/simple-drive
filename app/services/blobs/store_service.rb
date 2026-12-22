require "base64"

module Blobs
  class StoreService
    def self.call(id:, data:)
      new(id: id, data: data).call
    end

    def initialize(id:, data:)
      @id = id
      @encoded_data = data
    end

    def call
      validate_id!
      raw_bytes = decode_data!

      raise DuplicateBlobError, "Blob already exists" if Blob.exists?(id: @id)

      backend_name = Storage::Factory.current_backend_name
      adapter = Storage::Factory.build(backend_name)
      blob = nil

      ActiveRecord::Base.transaction do
        blob = Blob.create!(
          id: @id,
          size: raw_bytes.bytesize,
          storage_backend: backend_name
        )
        adapter.store(@id, raw_bytes)
      end

      [ blob, Base64.strict_encode64(raw_bytes) ]
    rescue ActiveRecord::RecordNotUnique
      raise DuplicateBlobError, "Blob already exists"
    rescue ActiveRecord::RecordInvalid => e
      if e.record.errors.of_kind?(:id, :taken)
        raise DuplicateBlobError, "Blob already exists"
      end

      raise InvalidInputError, e.record.errors.full_messages.to_sentence
    end

    private

    def validate_id!
      return if @id.is_a?(String) && !@id.strip.empty? && !@id.include?("\x00")

      raise InvalidInputError, "id must be a non-empty string"
    end

    def decode_data!
      unless @encoded_data.is_a?(String) && !@encoded_data.empty?
        raise InvalidInputError, "data must be a non-empty Base64 string"
      end

      Base64.strict_decode64(@encoded_data)
    rescue ArgumentError
      raise InvalidInputError, "data must be valid Base64"
    end
  end
end
