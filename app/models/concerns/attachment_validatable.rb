module AttachmentValidatable
  extend ActiveSupport::Concern

  ALLOWED_IMAGE_TYPES = %w[image/jpeg image/jpg image/png image/webp].freeze

  class_methods do
    def validates_image_attachment(*attributes)
      validate do
        max_bytes = ENV.fetch("MAX_UPLOAD_SIZE_MB", 5).to_i.megabytes
        max_mb = ENV.fetch("MAX_UPLOAD_SIZE_MB", 5).to_i

        attributes.each do |attr|
          attachment = public_send(attr)
          next unless attachment.attached?

          blobs = attachment.is_a?(ActiveStorage::Attached::Many) ? attachment.attachments.map(&:blob) : [ attachment.blob ]
          blobs.each do |blob|
            unless ALLOWED_IMAGE_TYPES.include?(blob.content_type)
              errors.add(attr, "must be a JPEG, PNG, or WebP image")
            end

            if blob.byte_size > max_bytes
              errors.add(attr, "must be smaller than #{max_mb} MB")
            end
          end
        end
      end
    end
  end
end
