# Quiet marks for the v0.3 workflow tools: a repeating item and one on hold,
# and the Select-mode checkbox on a to-do row or card tile.
module WorkflowHelper
  # "Repeats weekly" with the repeat icon, or nothing.
  def recurrence_note(item)
    return unless item.recurring?

    tag.span(class: "repeat-note", title: item.recurrence_label) { safe_join([ icon("repeat"), item.recurrence_label ]) }
  end

  # "On hold" in the waiting color, with the reason as its title, or nothing.
  def on_hold_note(item, reason: false)
    return unless item.on_hold?

    text = reason && item.on_hold_reason.present? ? item.on_hold_label : "On hold"
    tag.span(class: "hold-note", title: item.on_hold_label) { safe_join([ icon("circle-pause"), text ]) }
  end

  # A checkbox that belongs to the bulk form elsewhere on the page.
  def bulk_select_box(form_id, name, record, label)
    id = dom_id(record, :select)
    safe_join([
      label_tag(id, "Select #{label}", class: "visually-hidden"),
      check_box_tag("#{name}[]", record.id, false, id: id, form: form_id, class: "bulk-select__box",
        data: { bulk_select_target: "box", action: "bulk-select#count" })
    ])
  end
end
