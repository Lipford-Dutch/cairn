module SearchesHelper
  KIND_NAMES = { "card" => "Card", "step" => "Step", "todo" => "To-do", "message" => "Message",
                 "note" => "Note", "comment" => "Comment", "calendar_event" => "Event",
                 "check_in_answer" => "Check-in answer", "file" => "File", "link" => "Link" }.freeze

  # Escapes a search hit's text and shows its matched words highlighted.
  def search_marks(text)
    marked = ERB::Util.html_escape(text)
      .gsub(SearchEntry::MARK_START, "<mark>").gsub(SearchEntry::MARK_END, "</mark>")
    marked.html_safe # rubocop:disable Rails/OutputSafety -- escaped above; only <mark> is added
  end

  def search_kind_name(kind)
    KIND_NAMES.fetch(kind)
  end

  # Where a result opens: the item itself, or the card or item a step or
  # comment is on, scrolled to it.
  def search_result_path(result)
    if result.parent
      polymorphic_path([ result.project, result.parent ], anchor: dom_id(result.record))
    else
      polymorphic_path([ result.project, result.record ])
    end
  end

  # The heading of a result: its title, or for a comment what it is on.
  def search_result_title(result)
    if result.record.is_a?(Comment)
      safe_join([ "Comment on ", result.parent.title ])
    else
      search_marks(result.title)
    end
  end
end
