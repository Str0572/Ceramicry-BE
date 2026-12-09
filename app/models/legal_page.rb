class LegalPage < ApplicationRecord
  SLUGS = %w[
    terms-conditions
    privacy-policy
    shipping-policy
    cancellation-policy
    return-refund-policy
    contact-info
    grievance-redressal
  ].freeze

  validates :slug, presence: true, uniqueness: true, inclusion: { in: SLUGS }
  validates :title, :content, presence: true

  scope :active, -> { where(active: true) }

  def to_param
    slug
  end

  def self.seed_defaults!
    defaults = [
      {
        slug: "terms-conditions",
        title: "Terms & Conditions",
        content: "Welcome to Ceramicry. By placing an order on our platform, you agree to provide accurate delivery and contact details, abide by applicable GST invoicing rules, and comply with our 7-day return and cancellation policies."
      },
      {
        slug: "privacy-policy",
        title: "Privacy Policy",
        content: "Ceramicry collects only the personal data required to process orders, arrange deliveries, provide customer support, and comply with Indian tax laws. You may export your account data or request account deletion from your account privacy settings."
      },
      {
        slug: "shipping-policy",
        title: "Shipping Policy",
        content: "Orders are dispatched from our central studio within 1-2 business days. Free shipping applies on eligible orders above ₹10,000; otherwise a flat shipping charge of ₹199 applies unless overridden by pincode serviceability rules."
      },
      {
        slug: "cancellation-policy",
        title: "Cancellation Policy",
        content: "Orders can be cancelled prior to shipment directly from Order Details. Full or item-level refunds for prepaid orders are initiated back to the original payment method upon cancellation."
      },
      {
        slug: "return-refund-policy",
        title: "Return & Refund Policy",
        content: "Ceramicry offers a 7-day return window from the date of delivery for eligible undamaged or defective items. Returned items undergo quality inspection before restocking and refund initiation."
      },
      {
        slug: "contact-info",
        title: "Contact Information",
        content: "Ceramicry Studio — H-105, Street No 13, Jai Prakash Nagar, Ghonda, Delhi - 110053. Email: support@ceramicry.in | Phone: +91 99900-21009."
      },
      {
        slug: "grievance-redressal",
        title: "Grievance Redressal Information",
        content: "In compliance with Consumer Protection (E-Commerce) Rules, 2020, customers may raise grievances via the Help & Support portal or write to our Grievance Officer at support@ceramicry.in. We acknowledge grievances within 48 hours and aim to resolve within 30 days."
      }
    ]

    defaults.each do |attrs|
      find_or_create_by!(slug: attrs[:slug]) do |page|
        page.title = attrs[:title]
        page.content = attrs[:content]
        page.active = true
        page.published_at = Time.current
      end
    end
  end
end
