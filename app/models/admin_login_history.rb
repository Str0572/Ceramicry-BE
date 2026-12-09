class AdminLoginHistory < ApplicationRecord
  belongs_to :admin_user, optional: true

  validates :email, :status, :logged_in_at, presence: true

  scope :recent, -> { order(logged_in_at: :desc) }
end
