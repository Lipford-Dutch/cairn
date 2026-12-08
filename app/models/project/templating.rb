# A project can be marked as a template; a new project can start from one it
# whose starter can see (Project::TemplateCloner copies what it holds).
module Project::Templating
  extend ActiveSupport::Concern

  included do
    scope :templates, -> { where(template: true) }
  end

  def mark_as_template(by:, template: true)
    Access.new(by).change!(self)
    update!(template: template)
  end
end
