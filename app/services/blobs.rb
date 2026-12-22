module Blobs
  class Error < StandardError; end
  class InvalidInputError < Error; end
  class DuplicateBlobError < Error; end
end
