module Api
  # Public XML feeds for search engines and Google Merchant Center (free product listings).
  class FeedsController < ApplicationController
    skip_before_action :authenticate_request

    STATIC_PATHS = %w[/ /product /about /contact /faq /shipping-return /privacy-policy /terms-conditions /cookies-policy].freeze

    def sitemap
      xml = Rails.cache.fetch([ "feeds/sitemap", catalog_version ], expires_in: 1.hour) do
        Nokogiri::XML::Builder.new(encoding: "UTF-8") do |x|
          x.urlset(xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9") do
            STATIC_PATHS.each { |path| url_node(x, path, nil, path == "/" ? "1.0" : "0.5") }
            Category.find_each { |c| url_node(x, "/category/#{c.slug}", c.updated_at, "0.8") }
            Subcategory.includes(:category).find_each do |s|
              url_node(x, "/category/#{s.category.slug}/#{s.slug}", s.updated_at, "0.7") if s.category
            end
            Product.active.where(id: Variant.active.select(:product_id)).select(:id, :slug, :updated_at).find_each do |p|
              url_node(x, "/product/#{p.slug}", p.updated_at, "0.9")
            end
          end
        end.to_xml
      end
      render xml: xml
    end

    def google_merchant
      xml = Rails.cache.fetch([ "feeds/google_merchant", catalog_version ], expires_in: 1.hour) do
        settings = BusinessSetting.current
        Nokogiri::XML::Builder.new(encoding: "UTF-8") do |x|
          x.rss(version: "2.0", "xmlns:g" => "http://base.google.com/ns/1.0") do
            x.channel do
              x.title settings.business_name
              x.link site_url
              x.description "#{settings.business_name} product catalogue"
              Product.active.includes(Product::CARD_RELATIONS).find_each do |product|
                product.variants.reject(&:deleted?).each { |variant| merchant_item(x, product, variant, settings) }
              end
            end
          end
        end.to_xml
      end
      render xml: xml
    end

    private

    def catalog_version
      Rails.cache.fetch("catalog/version") { Time.current.to_f }
    end

    def site_url
      ENV.fetch("FRONTEND_URL", "http://localhost:3001").split(",").first.to_s.strip.chomp("/")
    end

    def url_node(x, path, lastmod, priority)
      x.url do
        x.loc "#{site_url}#{path}"
        x.lastmod lastmod.to_date.iso8601 if lastmod
        x.priority priority
      end
    end

    def merchant_item(x, product, variant, settings)
      image = variant.product_images.first || product.variants.find { |v| v.product_images.attached? }&.product_images&.first
      return unless image

      # Google requires the price the customer pays, i.e. including GST.
      with_gst = ->(amount) { product.tax_inclusive? ? amount.to_d : (amount.to_d * (1 + product.tax_rate.to_d / 100)).round(2) }
      sale = SalePricing.for(variant)
      price = with_gst.call(sale ? sale.original_price : variant.price)
      sale_price = sale ? with_gst.call(sale.price) : nil
      extra_images = variant.product_images.to_a.drop(1).first(9)
      x.item do
        x["g"].id variant.sku
        x["g"].item_group_id product.sku
        x.title [ product.name, variant.size, variant.color ].compact_blank.join(" - ").truncate(150)
        x.description ActionController::Base.helpers.strip_tags(product.description.to_s).squish.truncate(5000).presence || product.name
        x.link "#{site_url}/product/#{product.slug}"
        x["g"].image_link ImageUrl.for(image, width: 1200)
        x["g"].availability variant.available_quantity.positive? ? "in_stock" : "out_of_stock"
        x["g"].price format("%.2f INR", price)
        x["g"].sale_price format("%.2f INR", sale_price) if sale_price && sale_price < price
        extra_images.each { |img| x["g"].additional_image_link ImageUrl.for(img, width: 1200) }
        x["g"].mpn variant.sku
        x["g"].google_product_category "Home & Garden > Kitchen & Dining > Tableware"
        x["g"].material product.material if product.material.present?
        x["g"].brand product.brand.presence || settings.business_name
        x["g"].condition "new"
        x["g"].product_type [ product.subcategory&.category&.name, product.subcategory&.name ].compact.join(" > ")
        x["g"].identifier_exists "no"
        x["g"].color variant.color if variant.color.present?
        x["g"].size variant.size if variant.size.present?
      end
    end
  end
end
