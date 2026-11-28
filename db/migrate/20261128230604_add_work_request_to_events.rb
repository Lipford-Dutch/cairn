class AddWorkRequestToEvents < ActiveRecord::Migration[8.1]
  def change
    # The work request an event is about (M9), so a notification can find who asked.
    add_reference :events, :work_request, foreign_key: { on_delete: :cascade }
  end
end
