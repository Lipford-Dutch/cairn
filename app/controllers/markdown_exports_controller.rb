# Downloads a card, note, message or to-do as a Markdown file. Found through
# the project and Access, so a draft is its author's alone to export. A
# client exports what is shown to them: the file holds the item's title,
# facts, text and steps, all on its page, and no comments.
class MarkdownExportsController < ApplicationController
  include ProjectScoped

  open_to_clients :show

  def show
    item = find_item
    require_sight!(item)
    export = MarkdownExport.new(item, seen_by: access)
    send_data export.to_markdown, filename: export.filename, type: "text/markdown; charset=utf-8", disposition: "attachment"
  end

  private
    def find_item
      case params[:kind]
      when "cards" then Card.in_project(@project).find(params[:id])
      when "todos" then Todo.in_project(@project).find(params[:id])
      when "notes" then access.readable(@project.notes).find(params[:id])
      when "messages" then access.readable(@project.messages).find(params[:id])
      else raise ActiveRecord::RecordNotFound
      end
    end
end
