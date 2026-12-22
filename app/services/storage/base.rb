require "digest"

module Storage
  class Base
    def store(_id, _data)
      raise NotImplementedError, "#{self.class} must implement #store"
    end

    def retrieve(_id)
      raise NotImplementedError, "#{self.class} must implement #retrieve"
    end

    private

    def digest_key(id)
      Digest::SHA256.hexdigest(id.to_s)
    end
  end
end
