# A member's own shortlist of things to come back to (v0.2): a project, board,
# card, to-do list, to-do, message or note. Bookmarks are personal, like pins.
#
#   Bookmark.toggle!(record, by: member)  # => the bookmark, or nil once removed
#   Bookmark.visible_to(member)           # => [Bookmark, ...], newest first
#
# A bookmark is made only on something Access says the member can see, and
# every list asks Access again, so a bookmark on something the member has
# since lost (taken off the project, the item deleted or turned back into a
# draft) is silently left out rather than shown.
class Bookmark < ApplicationRecord
  TYPES = %w[ Project Board Card TodoList Todo Message Note Folder ProjectFile ProjectLink ].freeze
  LIMIT = 200

  belongs_to :member
  belongs_to :bookmarkable, polymorphic: true

  validates :bookmarkable_type, inclusion: { in: TYPES }
  validates :bookmarkable_id, uniqueness: { scope: %i[ member_id bookmarkable_type ] }

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # The record a type and id name, or nil when the type is not one that can
  # be bookmarked, the id is not a whole number, or there is no such record.
  def self.find_bookmarkable(type, id)
    return unless TYPES.include?(type) && (id.is_a?(Integer) || id.to_s.match?(/\A\d+\z/))

    type.constantize.find_by(id: id)
  end

  def self.bookmarkable?(record)
    TYPES.include?(record.class.name)
  end

  # Bookmarks the record for the member, who must be able to see it.
  def self.add!(record, by:)
    raise NotAllowed, "you cannot bookmark that" unless bookmarkable?(record) && !record.try(:trashed?)

    Access.new(by).see!(record)
    find_or_create_by!(member: by, bookmarkable: record)
  rescue ActiveRecord::RecordNotUnique
    find_by!(member: by, bookmarkable: record)
  end

  # Adds the bookmark, or removes it when there is one. Returns the bookmark
  # when it is on, nil when it is off.
  def self.toggle!(record, by:)
    existing = find_by(member: by, bookmarkable: record)
    existing ? existing.destroy! && nil : add!(record, by: by)
  end

  def self.for(record, member)
    find_by(member: member, bookmarkable: record) if member && bookmarkable?(record)
  end

  # The member's bookmarks on what they can still see, newest first.
  def self.visible_to(member, limit: LIMIT)
    access = Access.new(member)
    where(member: member).newest_first.limit(limit).includes(:bookmarkable).to_a
      .select { |bookmark| bookmark.bookmarkable && !bookmark.bookmarkable.try(:trashed?) && access.see?(bookmark.bookmarkable) }
  end

  def title
    case bookmarkable
    when Project, Board, TodoList, Folder then bookmarkable.name
    else bookmarkable.title
    end
  end

  def project
    bookmarkable.is_a?(Project) ? bookmarkable : bookmarkable.project
  end

  # "Project", "Board", "Card", "To-do list", "To-do", "Message" or "Note".
  def kind_name
    Bookmark.kind_name(bookmarkable)
  end

  def self.kind_name(record)
    { "TodoList" => "To-do list", "Todo" => "To-do", "ProjectFile" => "File", "ProjectLink" => "Link" }.fetch(record.class.name, record.class.name)
  end

  # Where it opens.
  def path
    Bookmark.path_for(bookmarkable)
  end

  def self.path_for(record)
    helpers = Rails.application.routes.url_helpers
    record.is_a?(Project) ? helpers.project_path(record) : helpers.polymorphic_path([ record.project, record ])
  end
end
