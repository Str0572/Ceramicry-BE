class ReturnItem < ApplicationRecord
  CONDITIONS = %w[unopened damaged defective used].freeze
  DISPOSITIONS = %w[pending restock damaged rejected].freeze

  belongs_to :return_request
  belongs_to :order_item

  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
  validates :condition, inclusion: { in: CONDITIONS }
  validates :disposition, inclusion: { in: DISPOSITIONS }
end
