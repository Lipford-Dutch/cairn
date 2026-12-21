# The container everything else lives in: boards, to-do lists and messages
# (M3 to M5), and the members who can see them. Who may see or change a project
# is decided by Access, never here or in a controller.
class Project < ApplicationRecord
  include Project::Archiving, Project::Roster, Project::Pinning, Project::Writings
  include Project::Vault
  include Project::AgentWork
  include Project::Tools, Project::Templating
  include Project::Integrations

  belongs_to :created_by, class_name: "Member"
  belongs_to :project_folder, optional: true
  has_many :labels, dependent: :destroy
  has_many :milestones, dependent: :destroy
  has_many :votes, dependent: :destroy
  has_many :reactions, dependent: :destroy
  has_many :calendar_events, dependent: :destroy
  has_many :calendar_feeds, dependent: :destroy
  has_many :check_ins, dependent: :destroy
  has_many :hill_chart_points, dependent: :destroy
  has_many :item_links, dependent: :delete_all

  normalizes :name, with: ->(name) { name.squish }
  normalizes :description, with: ->(text) { text.strip.presence }

  validates :name, presence: true, length: { maximum: 100 }
  validates :description, length: { maximum: 2000 }

  scope :by_name, -> { order(Arel.sql("lower(projects.name)"), :id) }

  # Starts a project with its creator as its first member. Returns the
  # project, unsaved with errors when the details are invalid.
  # Starting from a template copies its boards, lists, writing, labels and
  # tools (Project::TemplateCloner); the starter must be on its team.
  def self.start(by:, name:, description: nil, template: nil, project_folder_id: nil)
    access = Access.new(by)
    raise NotAllowed, "you cannot start a project" unless access.create_project?
    raise NotAllowed, "you cannot use that template" if template && !(template.template? && access.team_on?(template))

    project = new(name: name, description: description, created_by: by,
      project_folder: (access.folders.find(project_folder_id) if project_folder_id.present?))
    transaction do
      project.memberships.build(member: by)
      # An agent sees a project only while its owner is on it.
      project.memberships.build(member: by.owned_by) if by.agent?
      Project::TemplateCloner.new(template, into: project, by: by).clone! if project.save && template
    end
    project
  end

  # Renames or redescribes, sets which tools it shows, or moves it to a
  # folder (one shown to by, or none when blank); give any of them.
  # Returns false with errors when invalid.
  def revise(by:, **attributes)
    access = Access.new(by)
    access.change!(self)
    attributes = attributes.slice(:name, :description, :enabled_tools, :project_folder_id)
    if attributes.key?(:project_folder_id)
      id = attributes[:project_folder_id]
      attributes[:project_folder_id] = id.present? ? access.folders.find(id).id : nil
    end
    update(attributes)
  end

  # Puts the project in a folder, or takes it out with nil. Anyone who may
  # change the project may file it.
  def file_in(folder, by:)
    Access.new(by).change!(self)
    update!(project_folder: folder)
  end
end
