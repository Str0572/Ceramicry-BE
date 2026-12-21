module Importers
  class ProductImporter < BaseImporter
    private

    def import_row(row)
      name = row["name"].to_s.strip
      slug = row["slug"].to_s.strip
      sku = row["sku"].to_s.strip
      sub_slug = row["subcategory_slug"].to_s.strip
      material = row["material"].to_s.strip
      pieces_count = row["pieces_count"].to_s.strip
      brand = row["brand"].to_s.strip.presence
      is_featured = normalize_bool(row["is_featured"])
      is_new = normalize_bool(row["is_new"])
      tax_rate = row["tax_rate"].to_s.strip

      raise "name, slug, sku, subcategory_slug, material, pieces_count required" if [ name, slug, sku, sub_slug, material, pieces_count ].any?(&:blank?)

      subcategory = Subcategory.find_by(slug: sub_slug) || raise("No subcategory with slug \"#{sub_slug}\". Import it first.")
      product = Product.find_or_initialize_by(slug: slug)
      product.name = name
      product.sku = sku
      product.subcategory = subcategory
      product.material = material
      product.pieces_count = whole_number(pieces_count, "pieces_count")
      product.brand = brand
      product.is_featured = is_featured unless is_featured.nil?
      product.is_new = is_new unless is_new.nil?
      product.tax_rate = tax_rate.present? ? amount(tax_rate, "tax_rate") : 0
      # Optional columns: left alone when the column is absent or empty, so a re-import never wipes saved values.
      product.hsn_code = row["hsn_code"].to_s.strip if row["hsn_code"].to_s.strip.present?
      product.description = row["description"].to_s.strip if row["description"].to_s.strip.present?
      product.tax_category = row["tax_category"].to_s.strip if row["tax_category"].to_s.strip.present?
      tax_inclusive = normalize_bool(row["tax_inclusive"])
      product.tax_inclusive = tax_inclusive unless tax_inclusive.nil?
      active = normalize_bool(row["active"])
      product.active = active unless active.nil?
      if product.new_record?
        product.save!
        @results[:created] += 1
      else
        product.save!
        @results[:updated] += 1
      end
    end

    def normalize_bool(value)
      return nil if value.nil?
      v = value.to_s.strip.downcase
      return true if v.in?([ "true", "1", "yes", "y" ])
      return false if v.in?([ "false", "0", "no", "n" ])
      nil
    end
  end
end
