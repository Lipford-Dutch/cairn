module Cairn
  module Operations
    # The web routes that write and have no operation, each with why. A route
    # is either covered by an operation or here
    # (test/integration/operations_parity_test.rb).
    module Exemptions
      PEOPLE_DECIDE = "a vote is a person's own say; agents and tokens never cast or call one".freeze
      SIGNING_IN = "signing in and accounts belong to the browser".freeze
      TOKENS = "a token never makes, changes or revokes tokens, agents or who may start them".freeze
      OWNER = "running the install is for its owner, on the web or the command line".freeze
      PERSONAL = "a person's own view of Cairn, not shared work".freeze
      OUTSIDE = "it opens the project to people or services outside Cairn, so a person decides it on the web".freeze

      ALL = {
        "votes#create" => PEOPLE_DECIDE, "votes#update" => PEOPLE_DECIDE,
        "ballots#create" => PEOPLE_DECIDE, "ballots#update" => PEOPLE_DECIDE, "ballots#destroy" => PEOPLE_DECIDE,

        "sessions#create" => SIGNING_IN, "sessions#destroy" => SIGNING_IN, "first_runs#create" => SIGNING_IN, "joins#create" => SIGNING_IN,
        "password_resets#create" => SIGNING_IN, "password_resets#update" => SIGNING_IN, "passwords#update" => SIGNING_IN,
        "profiles#update" => SIGNING_IN, "profiles#remove_avatar" => SIGNING_IN, "profiles#email" => SIGNING_IN,

        "agents#create" => TOKENS, "agents#update" => TOKENS, "agents#destroy" => TOKENS, "agents#rotate" => TOKENS,
        "agents/starters#create" => TOKENS, "agents/starters#destroy" => TOKENS,
        "access_tokens#create" => TOKENS, "access_tokens#rotate" => TOKENS, "access_tokens#destroy" => TOKENS,
        "connector_tokens#create" => TOKENS, "connector_tokens#destroy" => TOKENS,
        "columns/automations#update" => "it starts agents whenever a card moves, so a person sets it up on the web",
        "columns/automations#destroy" => "set up, and so taken down, on the web",

        "members#destroy" => OWNER, "members#restore" => OWNER, "members#update" => OWNER, "members#ownership" => OWNER, "invitations#create" => OWNER, "invitations#destroy" => OWNER,
        "admin/dashboards#backup" => OWNER, "admin/dashboards#search_rebuild" => OWNER, "admin/imports#create" => OWNER,
        "admin/connected_apps#pairing_code" => OWNER, "admin/connected_apps#connect" => OWNER, "admin/connected_apps#pause" => OWNER,
        "admin/connected_apps#resume" => OWNER, "admin/connected_apps#disconnect" => OWNER, "admin/connected_apps#forget" => OWNER,
        "admin/connected_apps#destroy" => OWNER, "admin/connected_apps#update" => OWNER, "admin/connected_apps#resume_restored" => OWNER,

        "bookmarks#create" => PERSONAL, "bookmarks#destroy" => PERSONAL, "inbox#read" => PERSONAL, "inbox#read_all" => PERSONAL,
        "personal_notes#create" => PERSONAL, "personal_notes#update" => PERSONAL, "personal_notes#destroy" => PERSONAL, "personal_notes#promote" => PERSONAL,
        "projects/pins#create" => PERSONAL, "projects/pins#destroy" => PERSONAL,
        "projects/client_views#create" => PERSONAL, "projects/client_views#destroy" => PERSONAL, "subscriptions#update" => PERSONAL,
        "notification_settings#update" => PERSONAL, "notification_tests#create" => PERSONAL,
        "push_subscriptions#create" => PERSONAL, "push_subscriptions#destroy" => PERSONAL,
        "calendar_feeds#create" => PERSONAL, "calendar_feeds#destroy" => PERSONAL,
        "project_folders#create" => PERSONAL, "project_folders#update" => PERSONAL, "project_folders#destroy" => PERSONAL, "project_folders#place" => PERSONAL,

        "share_links#create" => OUTSIDE, "share_links#destroy" => OUTSIDE, "client_visibilities#update" => OUTSIDE,
        "webhooks#create" => OUTSIDE, "webhooks#update" => OUTSIDE, "webhooks#destroy" => OUTSIDE, "webhooks#rotate" => OUTSIDE, "webhooks#ping" => OUTSIDE,
        "webhook_deliveries#replay" => OUTSIDE, "github_settings#update" => OUTSIDE, "github_settings#rotate" => OUTSIDE,
        "webhooks/github#create" => "GitHub calls it, with its own signature",
        "projects/linked_records#create" => OUTSIDE, "projects/linked_records#destroy" => OUTSIDE,
        "link/acceptances#create" => OUTSIDE, "link/acceptances#destroy" => OUTSIDE,

        "uploads#create" => "the formatted-text editor's own; the API uploads with upload_files",
        "vault#reorder" => "ordering docs by hand, by dragging; update_note places a note",
        "projects/templates#create" => "a template is chosen when a person starts a project on the web",
        "projects/templates#destroy" => "a template is chosen when a person starts a project on the web",
        "check_in_answers#destroy" => "answer again to change an answer; taking one away is done on the web"
      }.freeze
    end
  end
end
