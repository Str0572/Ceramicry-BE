class NotificationTemplate < ApplicationRecord
  validates :event_type, presence: true, uniqueness: true
  validates :title_template, :body_template, presence: true

  def render(vars = {})
    rendered_title = title_template.dup
    rendered_body = body_template.dup
    vars.each do |k, v|
      token = "{{#{k}}}"
      rendered_title.gsub!(token, v.to_s)
      rendered_body.gsub!(token, v.to_s)
    end
    [ rendered_title, rendered_body ]
  end
end
