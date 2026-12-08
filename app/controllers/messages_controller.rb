# A project's message board: the list, posting, reading and editing a message.
# Drafts are found only by their author; see Access#readable.
class MessagesController < ApplicationController
  include ProjectScoped
  before_action :set_message, only: %i[ show edit update ]

  def index
    visible = access.readable(@project.messages).includes(:author, :rich_text_body, :comments)
    @pinned = visible.published.pinned.newest_first
    @messages = visible.published.unpinned.newest_first
    @drafts = visible.drafts.order(updated_at: :desc)
  end

  def show
  end

  def new
    access.change!(@project)
    @message = @project.messages.new
  end

  def create
    @message = Message.write(project: @project, by: Current.member, draft: params[:draft].present?, **message_params)
    if @message.persisted?
      redirect_to [ @project, @message ], notice: @message.draft? ? "Draft saved. Only you can see it." : "Message posted."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@message)
  end

  def update
    if @message.revise(by: Current.member, publish: params[:publish].present?, **message_params)
      redirect_to [ @project, @message ], notice: @message.draft? ? "Draft saved." : "Message saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_message
      @message = access.readable(@project.messages).find(params[:id])
    end

    def message_params
      params.expect(message: [ :title, :body ]).to_h.symbolize_keys
    end
end
