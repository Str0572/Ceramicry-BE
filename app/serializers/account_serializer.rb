class AccountSerializer < ActiveModel::Serializer
  attributes :id, :full_name, :mobile, :email, :email_verified, :created_at, :updated_at

  def email_verified
    object.email_verified?
  end

  has_many :addresses
end
