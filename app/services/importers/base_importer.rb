require "csv"

module Importers
  class BaseImporter
    attr_reader :file, :results, :errors

    def initialize(file)
      @file = file
      @results = { created: 0, updated: 0, failed: 0 }
      @errors = []
    end

    MAX_FILE_SIZE = 10.megabytes
    MAX_ROWS = 5_000

    def call
      size = file.respond_to?(:size) ? file.size.to_i : 0
      if size > MAX_FILE_SIZE
        @errors << "File is larger than #{MAX_FILE_SIZE / 1.megabyte} MB"
        return self
      end

      rows = parse_rows
      if rows.size > MAX_ROWS
        @errors << "File has #{rows.size} rows; the limit is #{MAX_ROWS}. Please split it."
        return self
      end

      ActiveRecord::Base.transaction do
        rows.each_with_index do |row, index|
          # Each row gets its own savepoint: one bad row is rolled back on its own
          # instead of aborting the whole PostgreSQL transaction for every row after it.
          ActiveRecord::Base.transaction(requires_new: true) { import_row(row) }
        rescue StandardError => e
          @results[:failed] += 1
          @errors << "Row #{index + 2}: #{e.message}"
        end
      end
      self
    rescue CSV::MalformedCSVError, Zip::Error, ArgumentError => e
      @errors << "Could not read the file: #{e.message}"
      self
    end

    private

    def parse_rows
      if xlsx?(file)
        xlsx_to_rows(file)
      else
        csv_to_rows(file)
      end
    end

    def csv_to_rows(uploaded_file)
      CSV.read(uploaded_file.path, headers: true).map { |r| r.to_h.transform_keys { |k| k.to_s.strip.downcase } }
    end

    def xlsx_to_rows(uploaded_file)
      xlsx = Roo::Spreadsheet.open(uploaded_file.path)
      sheet = xlsx.sheet(0)
      headers = sheet.row(1).map { |h| h.to_s.strip.downcase }
      (2..sheet.last_row).map do |i|
        row = sheet.row(i).map { |cell| plain_cell(cell) }
        headers.zip(row).to_h.transform_keys { |k| k.to_s.strip.downcase }
      end
    end

    # Excel stores every number as a decimal, so SKU 10045 would arrive as "10045.0" and never match.
    def plain_cell(cell)
      return cell.to_i.to_s if cell.is_a?(Float) && cell.finite? && cell == cell.to_i
      return cell.strip if cell.is_a?(String)

      cell
    end

    def whole_number(value, field)
      text = value.to_s.strip
      Integer(text, 10)
    rescue ArgumentError, TypeError
      raise "#{field} must be a whole number (got \"#{text}\")"
    end

    def amount(value, field)
      text = value.to_s.strip.delete(",")
      number = Float(text)
      raise "#{field} cannot be negative" if number.negative?

      number
    rescue ArgumentError, TypeError
      raise "#{field} must be a number (got \"#{value}\")"
    end

    def xlsx?(uploaded_file)
      File.extname(uploaded_file.original_filename).downcase.in?([ ".xlsx", ".xls" ]) rescue false
    end

    def import_row(_row)
      raise NotImplementedError
    end
  end
end
