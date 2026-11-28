class Session < ApplicationRecord
  belongs_to :member
  # Push stops for a device once its session ends (M10).
  has_many :push_subscriptions, dependent: :delete_all
end
