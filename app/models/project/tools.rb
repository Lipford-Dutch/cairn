# Which tools a project shows as tabs. enabled_tools is nil when every tool is
# on (every project before v0.4), or the list of tool keys that are. Turning a
# tool off hides its tab and its Overview section; its pages still answer, so
# nothing is lost and links keep working.
module Project::Tools
  extend ActiveSupport::Concern

  TOOLS = %w[ boards todos messages notes vault calendar check_ins ].freeze
  TOOL_LABELS = {
    "boards" => "Boards", "todos" => "To-dos", "messages" => "Messages", "notes" => "Notes",
    "vault" => "Docs & Files", "calendar" => "Calendar", "check_ins" => "Check-ins"
  }.freeze

  included do
    serialize :enabled_tools, coder: JSON
    normalizes :enabled_tools, with: ->(tools) { Project::Tools.normalize(tools) }, apply_to_nil: false
  end

  # Keeps known keys in their usual order; every tool on is stored as nil.
  def self.normalize(tools)
    return nil if tools.nil?

    keys = TOOLS & Array(tools).map(&:to_s)
    keys == TOOLS ? nil : keys
  end

  def tool_enabled?(key)
    enabled_tools.nil? || enabled_tools.include?(key.to_s)
  end

  def tools_enabled
    enabled_tools || TOOLS
  end
end
