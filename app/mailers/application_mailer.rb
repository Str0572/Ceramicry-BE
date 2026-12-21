class ApplicationMailer < ActionMailer::Base
  default from: "Ceramicry <ceramicry@gmail.com>"
  layout "mailer"

  before_action :load_brand

  private

  # Company details shown in the header and footer of every email.
  def load_brand
    @brand = BusinessSetting.current
    @brand_name = @brand.business_name.presence || "Ceramicry"
    @support_email = @brand.support_email.presence || "ceramicry@gmail.com"
    @support_phone = @brand.support_phone.presence
    @brand_address = @brand.address.presence
    @site_url = ENV.fetch("FRONTEND_URL", "https://ceramicry.pages.dev").split(",").first.to_s.strip.chomp("/")
  rescue StandardError
    @brand_name = "Ceramicry"
    @support_email = "ceramicry@gmail.com"
    @site_url = "https://ceramicry.pages.dev"
  end
end
