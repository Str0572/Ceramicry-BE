# One response envelope for every API endpoint.
#
#   success: { success: true,  data: ..., message?: "...", meta?: { pagination: {...} } }
#   failure: { success: false, errors: [{ code: "...", message: "...", field?: "..." }] }
module ApiResponse
  extend ActiveSupport::Concern

  class ApiError < StandardError
    attr_reader :status, :code, :field

    def initialize(message, status: :unprocessable_entity, code: "unprocessable", field: nil)
      super(message)
      @status = status
      @code = code
      @field = field
    end
  end

  private

  def render_success(data = nil, message: nil, meta: nil, status: :ok)
    body = { success: true }
    body[:data] = serialize_payload(data) unless data.nil?
    body[:message] = message if message.present?
    body[:meta] = meta if meta.present?
    render json: body, status: status
  end

  def render_error(errors, status: :unprocessable_entity, code: "unprocessable", field: nil)
    render json: { success: false, errors: normalize_errors(errors, code: code, field: field) }, status: status
  end

  def render_record_errors(record, status: :unprocessable_entity)
    errors = record.errors.map do |err|
      { code: "validation_failed", field: err.attribute.to_s == "base" ? nil : err.attribute.to_s, message: err.full_message }.compact
    end
    render json: { success: false, errors: errors.presence || [ { code: "validation_failed", message: "Invalid data" } ] }, status: status
  end

  def pagination_meta(scope)
    {
      pagination: {
        current_page: scope.current_page,
        total_pages: scope.total_pages,
        total_count: scope.total_count,
        per_page: scope.limit_value
      }
    }
  end

  def per_page_param(default = 10, max = 50)
    [ [ params.fetch(:per_page, default).to_i, 1 ].max, max ].min
  end

  def serialize_payload(data)
    case data
    when ActiveModel::Serializer, ActiveModelSerializers::SerializableResource
      data.as_json
    else
      data
    end
  end

  def normalize_errors(errors, code:, field:)
    Array.wrap(errors).flat_map do |err|
      case err
      when Hash
        h = err.symbolize_keys
        [ { code: (h[:code] || code).to_s, message: h[:message].to_s, field: h[:field] }.compact ]
      when ActiveModel::Errors
        err.map { |e| { code: "validation_failed", field: e.attribute.to_s, message: e.full_message } }
      else
        [ { code: code.to_s, message: err.to_s, field: field }.compact ]
      end
    end
  end
end
