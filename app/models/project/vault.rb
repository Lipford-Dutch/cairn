# A project's Docs & Files (v0.3): its folders, the files uploaded straight
# to it and its links. Its docs are its notes (Project::Writings). Files and
# links go before folders, so folders are empty when they are removed.
module Project::Vault
  extend ActiveSupport::Concern

  included do
    has_many :project_files, dependent: :destroy
    has_many :project_links, dependent: :destroy
    has_many :folders, dependent: :delete_all
  end
end
