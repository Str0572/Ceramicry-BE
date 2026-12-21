require "csv"

# Builds spreadsheet files that are safe to open and easy to audit.
#  * Text starting with = + - @ is prefixed with an apostrophe so Excel cannot run it as a formula
#    (a customer could otherwise type "=HYPERLINK(...)" as their name and attack whoever opens the report).
#  * A UTF-8 byte-order mark makes Excel show names in any language correctly.
#  * Money is written with exactly two decimals and times in Indian time.
module ReportCsv
  BOM = "\uFEFF".freeze
  FORMULA_START = /\A[=+\-@\t\r]/

  class Writer
    def initialize(csv)
      @csv = csv
    end

    def <<(row)
      @csv << row.map { |cell| ReportCsv.cell(cell) }
      self
    end
  end

  def self.generate(with_bom: true)
    body = CSV.generate do |csv|
      yield Writer.new(csv)
    end
    with_bom ? BOM + body : body
  end

  def self.cell(value)
    case value
    when nil then nil
    when BigDecimal then format("%.2f", value)
    when Float then format("%.2f", value)
    when ActiveSupport::TimeWithZone, Time, DateTime then value.in_time_zone("Asia/Kolkata").strftime("%d-%b-%Y %H:%M")
    when Date then value.strftime("%d-%b-%Y")
    when Integer, true, false then value
    else
      text = value.to_s
      text.match?(FORMULA_START) ? "'#{text}" : text
    end
  end
end
