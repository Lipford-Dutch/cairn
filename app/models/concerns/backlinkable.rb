# An item whose formatted text can point at other items in its project, and
# be pointed at: a card, a note, a message or a to-do. On save its text is
# read for [[Title]] references (an exact title, any case) and for links to
# another item's page (/projects/:project_id/cards/:id and the like), and the
# item's ItemLink rows are brought in line with what it finds. Who may see a
# link's source is asked of Access where it is shown, so a draft never shows.
module Backlinkable
  extend ActiveSupport::Concern

  TITLE_REFERENCE = /\[\[([^\[\]\n]{1,200})\]\]/
  PATH_REFERENCE = %r{/projects/(\d+)/(cards|notes|messages|todos)/(\d+)}
  KINDS = { "cards" => "Card", "notes" => "Note", "messages" => "Message", "todos" => "Todo" }.freeze

  included do
    has_many :outgoing_item_links, class_name: "ItemLink", as: :source, dependent: :delete_all
    has_many :incoming_item_links, class_name: "ItemLink", as: :target, dependent: :delete_all

    after_save :sync_item_links, if: :item_links_may_change?
  end

  class_methods do
    # The items of this kind in a project, for finding a reference.
    def linkable_in(project)
      respond_to?(:in_project) ? in_project(project) : where(project: project)
    end
  end

  # Brings the outgoing links in line with the text; returns the targets.
  def sync_item_links
    targets = referenced_items
    wanted = targets.map { |item| [ item.class.name, item.id ] }
    existing = outgoing_item_links.pluck(:target_type, :target_id)
    stale = existing - wanted
    stale.each { |type, id| outgoing_item_links.where(target_type: type, target_id: id).delete_all }
    (wanted - existing).each do |type, id|
      outgoing_item_links.create!(project: project, target_type: type, target_id: id)
    end
    targets
  end

  # The items in the same project this item's text refers to, itself excluded.
  def referenced_items
    text = formatted_text&.body
    return [] if text.blank? || project.nil?

    plain = text.to_plain_text.to_s
    html = text.to_html.to_s
    items = titles_in(plain).flat_map { |title| items_titled(title) }
    items += (html + " " + plain).scan(PATH_REFERENCE).filter_map do |project_id, kind, id|
      KINDS[kind].constantize.linkable_in(project).find_by(id: id) if project_id.to_i == project.id
    end
    items.uniq.reject { |item| item.class == self.class && item.id == id }
  end

  private
    def item_links_may_change?
      text = formatted_text
      previously_new_record? || (text && (text.changed? || text.saved_changes?))
    end

    def titles_in(plain)
      plain.scan(TITLE_REFERENCE).flatten.map(&:squish).compact_blank.uniq(&:downcase)
    end

    def items_titled(title)
      KINDS.values.flat_map do |class_name|
        klass = class_name.constantize
        klass.linkable_in(project).where(klass.arel_table[:title].lower.eq(title.downcase)).to_a
      end
    end
end
