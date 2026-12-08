# A member's own navigation aids (v0.2): bookmarks and the private scratchpad.
module Member::PersonalTools
  extend ActiveSupport::Concern

  included do
    has_many :bookmarks, dependent: :delete_all
    has_many :personal_notes, dependent: :delete_all
  end
end
