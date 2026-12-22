# Your projects: the list, starting one, its home page, and renaming it.
class ProjectsController < ApplicationController
  before_action :set_project, only: %i[ show edit update ]

  # Every active project, or with ?folder= those in one folder. Folders show
  # above the projects that are in none (v0.4.1).
  def index
    @projects = access.projects.active.by_name
      .includes(memberships: { member: [ :owned_by, { avatar_attachment: :blob } ] }).to_a
    @pinned_ids = Current.member.pins.pluck(:project_id)
    team_ids = access.team_projects.ids.to_set
    @folders = access.folders.ordered.to_a
    @folder = @folders.find { |folder| folder.id.to_s == params[:folder].to_s } if params[:folder].present?
    raise ActiveRecord::RecordNotFound if params[:folder].present? && @folder.nil?

    @folder_counts = @projects.filter_map(&:project_folder_id).tally
    @project_summary = Project::IndexSummary.for(@projects.select { |project| team_ids.include?(project.id) })
  end

  HubData = Data.define(:boards, :todo_lists, :milestones, :vault, :messages, :calendar, :check_ins, :hill_chart, :activity_events)
  BoardPreview = Data.define(:board, :open_count, :done_count, :total_count)
  MilestonePreview = Data.define(:milestone, :progress)
  VaultPreview = Data.define(:notes_count, :folders_count, :files_count, :links_count, :drafts_count, :recent_items)
  MessagesPreview = Data.define(:total_count, :recent, :drafts_count)
  CalendarPreview = Data.define(:upcoming_count, :upcoming_items)
  CheckInsPreview = Data.define(:active_count, :recent)

  def show
    @memberships = @project.memberships.includes(member: :owned_by).joins(:member).merge(Member.by_name)
    @hub = load_hub_data unless access.client_on?(@project)
  end

  # Someone who may not start a project (a client-only account) is told so
  # here, not after filling in the form.
  def new
    raise NotAllowed unless access.create_project?

    @project = Project.new(project_folder_id: access.folders.find_by(id: params[:folder])&.id)
    @templates = available_templates
    @folders = access.folders.ordered
  end

  def create
    template = available_templates.find(params[:template_id]) if params[:template_id].present?
    @project = Project.start(by: Current.member, template: template,
      **project_params.slice(:name, :description, :project_folder_id))
    @templates = available_templates
    @folders = access.folders.ordered
    if @project.persisted?
      redirect_to @project, notice: "Project started."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@project)
    @folders = access.folders.ordered
  end

  def update
    if @project.revise(by: Current.member, **project_params)
      redirect_to @project, notice: "Project saved."
    else
      @folders = access.folders.ordered
      render :edit, status: :unprocessable_entity
    end
  end

  private
    # A client (v0.4) reaches the project's page and nothing else here.
    def set_project
      @project = access.projects.find(params[:id])
      raise ActiveRecord::RecordNotFound if action_name != "show" && access.client_on?(@project)
    end

    # The tools list comes as checkboxes with a blank sentinel, so turning
    # every box off still sends the key.
    def project_params
      attributes = params.expect(project: [ :name, :description, :project_folder_id, enabled_tools: [] ]).to_h.symbolize_keys
      attributes[:enabled_tools] = attributes[:enabled_tools].compact_blank if attributes.key?(:enabled_tools)
      attributes
    end

    # Templates the member is on the team of, and so may start from.
    def available_templates
      access.team_projects.active.templates.by_name
    end

    def load_hub_data
      HubData.new(
        boards: @project.tool_enabled?(:boards) ? load_board_previews : [],
        todo_lists: @project.tool_enabled?(:todos) ? TodoList.where(project: @project).active.ordered.includes(:todos).to_a : [],
        milestones: load_milestone_previews,
        vault: (@project.tool_enabled?(:vault) || @project.tool_enabled?(:notes)) ? load_vault_preview : nil,
        messages: @project.tool_enabled?(:messages) ? load_messages_preview : nil,
        calendar: @project.tool_enabled?(:calendar) ? load_calendar_preview : nil,
        check_ins: @project.tool_enabled?(:check_ins) ? load_check_ins_preview : nil,
        hill_chart: (@project.tool_enabled?(:boards) || @project.tool_enabled?(:todos)) ? HillChart.new(@project) : nil,
        activity_events: Activity.new(Current.member, project: @project).events(limit: 5)
      )
    end

    def load_milestone_previews
      milestones = @project.milestones.ordered.to_a
      return [] if milestones.empty?

      progress = Milestone.progress_for(milestones)
      milestones.map { |milestone| MilestonePreview.new(milestone: milestone, progress: progress[milestone.id] || Milestone::EMPTY_PROGRESS) }
    end

    def load_board_previews
      boards = Board.active.where(project: @project).by_name.includes(:columns).to_a
      return [] if boards.empty?

      counts = Card.active.where(board_id: boards.map(&:id)).group(:board_id, :column_id).count
      boards.map do |board|
        cols = board.columns.to_a
        finishing = cols.size > 1 ? board.finishing_column(cols) : nil
        total = cols.sum { |column| counts[[ board.id, column.id ]].to_i }
        done = finishing ? counts[[ board.id, finishing.id ]].to_i : 0
        BoardPreview.new(board: board, open_count: total - done, done_count: done, total_count: total)
      end
    end

    def load_vault_preview
      readable_notes = access.readable(@project.notes)
      notes_count = readable_notes.published.count
      folders_count = @project.folders.count
      files_count = @project.project_files.not_trashed.count
      links_count = @project.project_links.not_trashed.count
      drafts_count = readable_notes.drafts.count

      recent_folders = @project.folders.where(parent_id: nil).ordered.limit(2).to_a
      recent_notes = readable_notes.published.includes(:rich_text_body).order(Arel.sql("COALESCE(edited_at, published_at, created_at) DESC"), :id).limit(3).to_a
      recent_files = @project.project_files.not_trashed.includes(file_attachment: :blob).order(created_at: :desc, id: :desc).limit(2).to_a
      recent_links = @project.project_links.not_trashed.order(created_at: :desc, id: :desc).limit(2).to_a

      mixed = (recent_notes + recent_files + recent_links)
        .sort_by { |item| -(item.is_a?(Note) ? (item.edited_at || item.published_at || item.created_at) : item.created_at).to_f }
      recent_items = (recent_folders + mixed).first(4)

      VaultPreview.new(
        notes_count: notes_count,
        folders_count: folders_count,
        files_count: files_count,
        links_count: links_count,
        drafts_count: drafts_count,
        recent_items: recent_items
      )
    end

    def load_messages_preview
      readable = access.readable(@project.messages)
      total_count = readable.published.count
      pinned = readable.published.pinned.newest_first.includes({ author: :owned_by }, :rich_text_body, :comments).limit(3).to_a
      remaining = [ 3 - pinned.size, 0 ].max
      unpinned = remaining.positive? ? readable.published.unpinned.newest_first.includes({ author: :owned_by }, :rich_text_body, :comments).limit(remaining).to_a : []
      MessagesPreview.new(total_count: total_count, recent: pinned + unpinned, drafts_count: readable.drafts.count)
    end

    def load_calendar_preview
      today = viewer_time_zone.today
      horizon = today + 30.days
      grid = Calendar::Grid.new(Current.member, start_date: today, weeks: 5, project: @project, zone: viewer_time_zone)
      upcoming = grid.days.select { |day| day >= today && day <= horizon }.flat_map { |day| grid.items_on(day) }
      CalendarPreview.new(upcoming_count: upcoming.size, upcoming_items: upcoming.first(3))
    end

    def load_check_ins_preview
      active = @project.check_ins.active.ordered.to_a
      CheckInsPreview.new(active_count: active.size, recent: active.first(3))
    end
end
