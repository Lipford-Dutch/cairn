# What links a card to the world outside (v0.4): GitHub pull requests and
# issues, and public share links. Both carry the card's project, so a card
# moved to another project takes them along.
module Card::Integrations
  extend ActiveSupport::Concern

  included do
    has_many :github_links, -> { order(:id) }, dependent: :destroy
    after_update :rehome_integrations, if: :saved_change_to_board_id?
  end

  private
    def rehome_integrations
      github_links.update_all(project_id: project.id)
      share_links.update_all(project_id: project.id)
    end
end
