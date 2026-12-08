# One item a search found: the record (a card, step, to-do, message, note or
# comment), its project, and its title and matching text with the matched
# words between SearchEntry::MARK_START and MARK_END. The text is plain; a
# view escapes it before turning the marks into highlights.
class Search::Result
  attr_reader :record, :title, :excerpt

  # Loads the records behind index hits, in the hits' order, keeping only
  # those Access says the member may see.
  def self.load(hits, access)
    groups = hits.group_by { |hit| hit["searchable_type"] }.slice(*SearchEntry::MODELS)
    records = groups.flat_map do |type, group|
      type.constantize.where(id: group.map { |hit| hit["searchable_id"] }).to_a
    end.index_by { |record| [ record.class.name, record.id ] }

    hits.filter_map do |hit|
      record = records[[ hit["searchable_type"], hit["searchable_id"] ]]
      next if record.nil? || record.try(:trashed?)

      new(record, hit["title"], hit["excerpt"]) if access.see?(record)
    end
  end

  def initialize(record, title, excerpt)
    @record, @title, @excerpt = record, title.to_s, excerpt.to_s
  end

  # card, step, todo, message, note, comment, file or link.
  def kind
    Search::KIND_TYPES.key(record.class.name) || record.class.name.underscore
  end

  def project
    record.project
  end

  # The item a step or comment is on; nil for anything else.
  def parent
    case record
    when Step then record.card
    when CheckInAnswer then record.check_in
    when Comment then record.commentable.is_a?(CheckInAnswer) ? record.commentable.check_in : record.commentable
    end
  end
end
