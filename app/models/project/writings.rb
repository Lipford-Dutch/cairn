# A project's message board and notes (M5).
module Project::Writings
  extend ActiveSupport::Concern

  included do
    has_many :messages, dependent: :destroy
    has_many :notes, dependent: :destroy
  end
end
