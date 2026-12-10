module Api
  class MarketingController < ApplicationController
    skip_before_action :authenticate_request

    def campaigns
      campaigns = Rails.cache.fetch("marketing/active_campaigns", expires_in: 2.minutes) do
        MarketingCampaign.currently_active.includes(:offer).map do |c|
          {
            id: c.id, title: c.title, slug: c.slug, campaign_type: c.campaign_type,
            banner_title: c.banner_title, banner_subtitle: c.banner_subtitle,
            cta_text: c.cta_text, cta_url: c.cta_url, offer_code: c.offer&.code,
            starts_at: c.starts_at, ends_at: c.ends_at
          }
        end
      end
      record_impressions(campaigns.map { |c| c[:id] })
      render_success(campaigns)
    end

    def track_click
      campaign = MarketingCampaign.find_by!(slug: params[:slug])
      MarketingCampaign.increment_counter(:clicks_count, campaign.id) if count_once?("click/#{campaign.id}")
      render_success(nil)
    end

    def recover_cart
      event = AbandonedCartEvent.find_by!(recovery_token: params[:token])
      render_success({ cart_total: event.cart_total.to_f, items_count: event.items_count, status: event.status })
    end

    def public_config
      settings = BusinessSetting.current
      data = settings.public_config.merge(
        legal_pages: LegalPage.active.order(:id).map { |p| { slug: p.slug, title: p.title } }
      )
      render_success(data)
    end

    def legal_page
      page = LegalPage.active.find_by!(slug: params[:slug])
      render_success(page.slice(:slug, :title, :content, :version, :published_at))
    end

    private

    # Impressions/clicks are counted once per visitor per hour and never for crawlers.
    def count_once?(key)
      return false if bot_request?

      Rails.cache.write("mkt/#{key}/#{Digest::SHA256.hexdigest(request.remote_ip.to_s)[0, 16]}", true, expires_in: 1.hour, unless_exist: true)
    end

    def record_impressions(ids)
      fresh = ids.select { |id| count_once?("imp/#{id}") }
      MarketingCampaign.where(id: fresh).update_all("impressions_count = impressions_count + 1") if fresh.any?
    end
  end
end
