module Api
  class MarketingController < ApplicationController
    skip_before_action :authenticate_request

    def campaigns
      campaigns = MarketingCampaign.currently_active.includes(:offer)
      campaigns.each { |c| MarketingCampaign.increment_counter(:impressions_count, c.id) }

      render json: {
        success: true,
        data: campaigns.map do |c|
          {
            id: c.id,
            title: c.title,
            slug: c.slug,
            campaign_type: c.campaign_type,
            banner_title: c.banner_title,
            banner_subtitle: c.banner_subtitle,
            cta_text: c.cta_text,
            cta_url: c.cta_url,
            offer_code: c.offer&.code,
            starts_at: c.starts_at,
            ends_at: c.ends_at
          }
        end
      }, status: :ok
    end

    def track_click
      campaign = MarketingCampaign.find_by!(slug: params[:slug])
      MarketingCampaign.increment_counter(:clicks_count, campaign.id)
      render json: { success: true }, status: :ok
    end

    def recover_cart
      event = AbandonedCartEvent.find_by!(recovery_token: params[:token])
      render json: {
        success: true,
        data: {
          cart_total: event.cart_total.to_f,
          items_count: event.items_count,
          status: event.status
        }
      }, status: :ok
    end

    def public_config
      settings = BusinessSetting.current
      LegalPage.seed_defaults! if LegalPage.none?

      render json: {
        success: true,
        data: settings.public_config.merge(
          legal_pages: LegalPage.active.order(:id).map { |p| { slug: p.slug, title: p.title } }
        )
      }, status: :ok
    end

    def legal_page
      LegalPage.seed_defaults! if LegalPage.none?
      page = LegalPage.active.find_by!(slug: params[:slug])
      render json: {
        success: true,
        data: {
          slug: page.slug,
          title: page.title,
          content: page.content,
          version: page.version,
          published_at: page.published_at
        }
      }, status: :ok
    end
  end
end
