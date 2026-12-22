class Blob < ApplicationRecord
  self.primary_key = "id"

  validates :id, presence: true, uniqueness: true
  validates :size, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :storage_backend, presence: true

  def as_api_json(encoded_data)
    {
      id: id,
      data: encoded_data,
      size: size.to_s,
      created_at: created_at.utc.iso8601
    }
  end
end
