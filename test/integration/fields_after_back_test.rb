require "test_helper"

# FieldsHelper: a browser that loads a page again may not put old values back in
# its fields. Every page with a field is opened here, and every field looked at.
class FieldsAfterBackTest < ActionDispatch::IntegrationTest
  FIELD = /<(input|select|textarea)\b(?!.*type="(hidden|file)")|\b(form|box)\.(?!label|submit|button|hidden_field|file_field|object|rich_textarea)\w+|\b(text_field|url_field|check_box|select)_tag\b/
  # Shown only with a chat connected (Link v1).
  NOT_OPENED = %w[ app/views/projects/_linked_records.html.erb ]
  FOR_PASSWORD_MANAGERS = %w[ username current-password new-password name organization-title ]

  setup do
    @project = projects(:alpha)
    @owner = members(:owner)
    @seen = Set.new
    @views = ActiveSupport::Notifications.subscribe(/render_(template|partial|collection)\.action_view/) do |event|
      @seen << event.payload[:identifier].to_s.delete_prefix("#{Rails.root}/")
    end
  end

  teardown { ActiveSupport::Notifications.unsubscribe(@views) }

  test "no field of any page takes back an old value" do
    card, todo = cards(:frame_walls), todos(:nails)
    @project.milestones.create!(name: "Framing done", due_on: 1.month.from_now, created_by: @owner)
    [ card, todo ].each { |item| item.revise(by: @owner, on_hold: true, on_hold_reason: "Waiting for steel") }

    _, token = ShareLink.issue!(shareable: card, by: @owner)
    file = ProjectFile.upload(project: @project, by: @owner, files: [ fixture_file_upload("photo.png", "image/png") ]).first
    note = @owner.personal_notes.create!(title: "Order nails")
    members(:pats_agent).update!(owned_by: @owner)
    ProjectFolder.make(by: @owner, name: "Houses")

    with_mail { look_at new_password_reset_path }
    look_at new_session_path, join_path(invitations(:open).token), edit_password_reset_path(@owner.password_reset_token), share_path(token: token)
    sign_in_as @owner
    look_at(
      root_path, projects_path, new_project_path, archived_projects_path, project_path(@project), edit_project_path(@project), project_people_path(@project),
      project_board_path(@project, card.board), project_board_path(@project, card.board, view: "table"), new_project_board_path(@project), edit_project_board_path(@project, card.board),
      project_card_path(@project, card), edit_project_card_path(@project, card), new_project_card_transfer_path(@project, card),
      project_todo_path(@project, todo), edit_project_todo_path(@project, todo), new_project_todo_transfer_path(@project, todo),
      project_todo_list_path(@project, todo.todo_list), new_project_todo_list_path(@project), edit_project_todo_list_path(@project, todo.todo_list),
      edit_project_column_automation_path(@project, card.column), project_labels_path(@project), project_webhooks_path(@project),
      project_check_in_path(@project, check_ins(:weekly_alpha)), new_project_check_in_path(@project),
      new_project_milestone_path(@project), new_project_message_path(@project), new_project_note_path(@project), new_project_folder_path(@project), new_project_project_file_path(@project), new_project_project_link_path(@project),
      new_project_calendar_event_path(@project), calendar_path, project_calendar_path(@project),
      project_hill_chart_path(@project), assignments_path, project_vault_path(@project), search_path(q: "frame"),
      profile_path, members_path, edit_member_path(members(:person)), notification_settings_path, agents_path, personal_notes_path, new_personal_note_path, connected_apps_path, admin_path, admin_import_path, edit_project_project_file_path(@project, file), personal_note_path(note), command_palette_path, command_palette_path(create: "card", project_id: @project.id, target_project_id: @project.id, board_id: card.board_id)
    )

    missing = Rails.root.glob("app/views/**/*.erb").select { |view| view.each_line.any?(FIELD) }.map { |view| view.relative_path_from(Rails.root).to_s } - @seen.to_a - NOT_OPENED
    assert_empty missing, "no page here shows the fields of"
  end

  test "nor does the first setup" do
    empty_install
    look_at new_first_run_path
  end

  test "the reason is sent without the tick, and the tick without the reason" do
    sign_in_as @owner
    card = cards(:frame_walls)
    card.revise(by: @owner, on_hold: true, on_hold_reason: "Waiting for steel")
    get project_card_path(@project, card)
    sent = css_select("#card-on-hold form").map { |form| form.css("[name^='card[']").map { |field| field["name"] }.uniq }
    assert_equal [ [ "card[on_hold]" ], [ "card[on_hold_reason]" ] ], sent

    patch project_card_path(@project, card), params: { card: { on_hold_reason: "Waiting for bolts" } }
    assert_equal [ true, "Waiting for bolts" ], card.reload.then { |now| [ now.on_hold?, now.on_hold_reason ] }

    # Someone took it off hold meanwhile: it stays off.
    card.revise(by: @owner, on_hold: false)
    patch project_card_path(@project, card), params: { card: { on_hold_reason: "Waiting for bolts" } }
    assert_equal [ false, nil ], card.reload.then { |now| [ now.on_hold?, now.on_hold_reason ] }
  end

  private
    def with_mail
      before, ENV["CAIRN_SMTP_HOST"] = ENV["CAIRN_SMTP_HOST"], "smtp.example.test"
      yield
    ensure
      ENV["CAIRN_SMTP_HOST"] = before
    end

    def look_at(*paths)
      paths.each do |path|
        get path
        assert_response :success, path
        look_at_page(path)
      end
    end

    def look_at_page(path)
      css_select("form").each { |form| assert_equal "off", form["autocomplete"], "#{path}: form to #{form["action"]}" if form.at_css("input:not([type=hidden]):not([type=submit]), select, textarea") }
      css_select("input, select, textarea").each do |field|
        next if field["type"].in?(%w[ hidden submit file button ])
        assert_includes [ "off", *FOR_PASSWORD_MANAGERS ], field["autocomplete"], "#{path}: #{field}"
      end
    end
end
