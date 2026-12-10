# Builds image URLs that go straight to the CDN instead of through a Rails redirect.
#
# With the Cloudinary Active Storage service the URL is a Cloudinary delivery URL with
# automatic format (WebP/AVIF), automatic quality and a width limit. With the local Disk
# service (development) it falls back to the normal Rails blob URL.
module ImageUrl
  module_function

  def for(attachment, width: nil)
    return nil if attachment.blank?

    blob = attachment.respond_to?(:blob) ? attachment.blob : attachment
    return nil unless blob

    service = blob.service
    if defined?(ActiveStorage::Service::CloudinaryService) && service.is_a?(ActiveStorage::Service::CloudinaryService)
      options = { secure: true, fetch_format: :auto, quality: :auto, resource_type: :image }
      options.merge!(width: width, crop: :limit) if width
      Cloudinary::Utils.cloudinary_url(service.public_id(blob.key), options)
    else
      Rails.application.routes.url_helpers.rails_blob_url(blob, only_path: false)
    end
  rescue StandardError => e
    Rails.logger.warn("[ImageUrl] #{e.class}: #{e.message}")
    nil
  end
end
