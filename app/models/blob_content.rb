class BlobContent < ApplicationRecord
  validates :blob_id, presence: true, uniqueness: true
  validate :validate_data_not_nil

  private

  # Avoid presence validation because Rails considers whitespace-only binary strings blank.
  def validate_data_not_nil
    errors.add(:data, "can't be nil") if data.nil?
  end
end
