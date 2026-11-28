# Each member pins the projects they use most; pins are personal.
module Project::Pinning
  extend ActiveSupport::Concern

  included do
    has_many :pins, dependent: :destroy
  end

  def pinned_by?(member)
    pins.exists?(member: member)
  end

  def pin!(by:)
    Access.new(by).see!(self)
    pins.find_or_create_by!(member: by)
  end

  def unpin!(by:)
    pins.where(member: by).destroy_all
  end
end
