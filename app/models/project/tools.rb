# Which tools a project shows as tabs. enabled_tools is nil when every tool is
# on (every project before v0.4), or the list of tool keys that are. Turning a
# tool off hides its tab and its Overview section; its pages still answer, so
# nothing is lost and links keep working.
#
# Docs live in Docs & Files ("vault"). There was a separate Notes tool until
# 2026-12; "notes" is still understood and means Docs & Files, so a project
# that had either on has Docs & Files on.
module Project::Tools
  extend ActiveSupport::Concern

  TOOLS = %w[ boards todos messages vault calendar check_ins ].freeze
  TOOL_LABELS = {
    "boards" => "Boards", "todos" => "To-dos", "messages" => "Messages",
    "vault" => "Docs & Files", "calendar" => "Calendar", "check_ins" => "Check-ins"
  }.freeze
  # Old names still understood, and the tool each now means.
  ALIASES = { "notes" => "vault" }.freeze

  included do
    serialize :enabled_tools, coder: JSON
    normalizes :enabled_tools, with: ->(tools) { Project::Tools.normalize(tools) }, apply_to_nil: false
  end

  # Keeps known keys in their usual order; every tool on is stored as nil.
  def self.normalize(tools)
    return nil if tools.nil?

    keys = TOOLS & Array(tools).map { |key| ALIASES.fetch(key.to_s, key.to_s) }
    keys == TOOLS ? nil : keys
  end

  def tool_enabled?(key)
    key = ALIASES.fetch(key.to_s, key.to_s)
    enabled_tools.nil? || enabled_tools.include?(key) || (key == "vault" && enabled_tools.include?("notes"))
  end

  def tools_enabled
    enabled_tools || TOOLS
  end
end
