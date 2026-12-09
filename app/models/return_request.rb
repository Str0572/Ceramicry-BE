class ReturnRequest < ApplicationRecord
  STATUSES = %w[
    requested
    approved
    rejected
    pickup_scheduled
    received
    inspected
    refunded
    closed
  ].freeze

  INSPECTION_STATUSES = %w[pending restock damaged rejected mixed].freeze

  belongs_to :order
  belongs_to :account
  belongs_to :reviewed_by, class_name: "AdminUser", optional: true
  has_many :return_items, dependent: :destroy
  has_many :refunds, dependent: :nullify
  has_many :credit_notes, dependent: :nullify
  has_many_attached :images

  validates :return_number, presence: true, uniqueness: true
  validates :reason, presence: true, length: { minimum: 3, maximum: 500 }
  validates :status, inclusion: { in: STATUSES }
  validates :inspection_status, inclusion: { in: INSPECTION_STATUSES }
  validate :validate_images

  before_validation :assign_return_number, on: :create

  scope :recent, -> { order(created_at: :desc) }

  def to_param
    return_number
  end

  private

  def assign_return_number
    self.return_number ||= "RET#{Time.current.strftime('%Y%m%d')}#{SecureRandom.alphanumeric(4).upcase}"
  end

  def validate_images
    return unless images.attached?

    max_size = ENV.fetch("MAX_UPLOAD_SIZE_MB", 5).to_i.megabytes
    allowed_types = %w[image/jpeg image/png image/webp]
    images.each do |img|
      errors.add(:images, "exceeds #{max_size / 1.megabyte}MB limit") if img.blob.byte_size > max_size
      errors.add(:images, "must be JPEG, PNG, or WEBP") unless allowed_types.include?(img.blob.content_type)
    end
  end
end
