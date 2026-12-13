# An optional priority on a card: urgent, high, normal or low. Unset is the
# usual case and shows nothing; a card only wears a priority someone gave it.
# Stored as a small integer so the most pressing sorts first, and spoken as
# its name everywhere else (forms, the HTTP API, MCP).
module Card::Priority
  extend ActiveSupport::Concern

  LEVELS = { "urgent" => 0, "high" => 1, "normal" => 2, "low" => 3 }.freeze
  NAMES = LEVELS.keys.freeze
  # Where an unset priority sorts: with normal, ahead of low.
  UNSET_RANK = LEVELS.fetch("normal")

  included do
    enum :priority, LEVELS, prefix: true, validate: { allow_nil: true, message: "must be urgent, high, normal or low" }
    normalizes :priority, with: ->(value) { value.to_s.strip.downcase.presence }
  end

  class_methods do
    # For a select: a blank choice for none, then each level by name.
    def priority_options
      [ [ "None", "" ] ] + NAMES.map { |name| [ name.capitalize, name ] }
    end

    def priority_rank(name)
      name ? LEVELS.fetch(name.to_s) : UNSET_RANK
    end
  end

  def priority_label
    priority&.capitalize
  end

  def priority_rank
    self.class.priority_rank(priority)
  end
end
