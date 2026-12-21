# A project's message board: the list, posting, reading and editing a message.
# Drafts are found only by their author; see Access#readable.
class MessagesController < ApplicationController
  include ProjectScoped
  open_to_clients :index, :show
  before_action :set_message, only: %i[ show edit update ]

  # Messages shown at once; "Older messages" shows the next ones.
  PER_PAGE = 30

  def index
    @category = Message::CATEGORIES.include?(params[:category].to_s) ? params[:category].to_s : nil
    @page = params[:page].to_s.match?(/\A\d{1,4}\z/) ? [ params[:page].to_i, 1 ].max : 1
    visible = access.readable(@project.messages).includes(:author, :rich_text_body, :comments)
    filtered = visible.published.in_category(@category)
    @pinned = @page == 1 ? filtered.pinned.newest_first : filtered.none
    @messages = filtered.unpinned.newest_first.offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    @older = @messages.size > PER_PAGE
    @messages = @messages.first(PER_PAGE)
    @drafts = @page == 1 ? visible.drafts.order(updated_at: :desc) : visible.none
  end

  def show
  end

  def new
    access.change!(@project)
    @message = @project.messages.new
  end

  def create
    @message = Message.write(
      project: @project,
      by: Current.member,
      draft: params[:draft].present?,
      notify_member_ids: notify_member_ids_param,
      **message_params
    )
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
    if @message.revise(
      by: Current.member,
      publish: params[:publish].present?,
      notify_member_ids: notify_member_ids_param,
      **message_params
    )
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
      params.expect(message: [ :title, :body, :category ]).to_h.symbolize_keys
    end

    def notify_member_ids_param
      return :default unless params.key?(:notify_selection_present) || params.key?(:notify_member_ids)

      Array(params[:notify_member_ids]).compact_blank
    end
end
