# Commenting on a card, to-do, message or note, and editing or deleting your
# own comment. The item is found through the access check, so an item you
# cannot see (another project, someone's draft) is not found, and so is any
# comment on it.
class CommentsController < ApplicationController
  include ProjectScoped
  open_to_clients :create, :edit, :update, :destroy

  COMMENTABLES = { card_id: :cards, todo_id: :todos, message_id: :messages, note_id: :notes,
                   calendar_event_id: :calendar_events, event_id: :calendar_events,
                   check_in_answer_id: :check_in_answers,
                   project_file_id: :project_files, project_link_id: :project_links }.freeze

  before_action :set_comment, only: %i[ edit update destroy ]

  def create
    commentable = find_commentable
    comment = commentable.comment(by: Current.member, body: params.expect(comment: [ :body ])[:body])
    flash[:alert] = comment.errors.full_messages.to_sentence unless comment.persisted?
    redirect_to item_path(commentable, comment.persisted? ? comment : nil), status: :see_other
  end

  def edit
    access.change!(@comment)
  end

  def update
    if @comment.revise(by: Current.member, body: params.expect(comment: [ :body ])[:body])
      redirect_to item_path(@comment.commentable, @comment), notice: page_notice("Comment saved."), status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @comment.remove(by: Current.member)
    redirect_to item_path(@comment.commentable), notice: page_notice("Comment deleted."), status: :see_other
  end

  private
    def find_commentable
      key = COMMENTABLES.keys.find { |name| params.key?(name) }
      items_of(COMMENTABLES[key]).find(params[key]).tap { |item| require_sight!(item) }
    end

    def items_of(kind)
      case kind
      when :cards then Card.in_project(@project).not_trashed
      when :todos then Todo.in_project(@project).not_trashed
      when :messages then access.readable(@project.messages).not_trashed
      when :notes then access.readable(@project.notes).not_trashed
      when :calendar_events then @project.calendar_events
      when :check_in_answers then CheckInAnswer.in_project(@project)
      when :project_files then @project.project_files.not_trashed
      when :project_links then @project.project_links.not_trashed
      end
    end

    # A comment is found only on an item in this project that the member can see.
    def set_comment
      @comment = Comment.find(params[:id])
      raise ActiveRecord::RecordNotFound unless @comment.project == @project && access.see?(@comment)
    end

    def item_path(commentable, comment = nil)
      if commentable.is_a?(CheckInAnswer)
        project_check_in_path(@project, commentable.check_in, anchor: comment ? helpers.dom_id(comment) : helpers.dom_id(commentable))
      else
        polymorphic_path([ @project, commentable ], anchor: comment && helpers.dom_id(comment))
      end
    end
end
