require "test_helper"

class AccessTokenTest < ActiveSupport::TestCase
  setup { @pat = members(:person) }

  test "a personal token acts as its person, with the scopes given and no more" do
    record, secret = AccessToken.issue_personal!(@pat, name: " n8n ", scopes: %w[ write owner ], by: @pat)
    assert secret.start_with?("cairnp_")
    assert_equal [ "n8n", %w[ read write ] ], [ record.name, record.granted_scopes ]

    found = AccessToken.authenticate(secret)
    assert_equal [ @pat, found ], [ found.member, found.member.access_token ]
    assert_not found.member.read_only?
    assert_not found.member.starts_agents?
  end

  test "with no scopes it only reads; manage and start_agents bring write" do
    _record, secret = AccessToken.issue_personal!(@pat, name: "Reader", by: @pat)
    assert AccessToken.authenticate(secret).member.read_only?
    assert_equal "write start_agents", AccessToken.normalize_scopes(%w[ start_agents ])
  end

  test "only its person makes, rotates or revokes one, and never through a token" do
    assert_raises(NotAllowed) { AccessToken.issue_personal!(@pat, name: "x", by: members(:owner)) }
    assert_raises(NotAllowed) { AccessToken.issue_personal!(members(:pats_agent), name: "x", by: members(:pats_agent)) }
    record, secret = AccessToken.issue_personal!(@pat, name: "x", scopes: %w[ write manage start_agents ], by: @pat)
    acting = AccessToken.authenticate(secret).member
    assert_raises(NotAllowed) { AccessToken.issue_personal!(acting, name: "y", by: acting) }
    assert_raises(NotAllowed) { record.rotate!(by: acting) }
    assert_raises(NotAllowed) { record.revoke!(by: members(:teammate)) }
  end

  test "rotating keeps the name and scopes, and the old one stops" do
    record, old = AccessToken.issue_personal!(@pat, name: "CI", scopes: %w[ manage ], by: @pat)
    renewed, secret = record.rotate!(by: @pat)
    assert_nil AccessToken.authenticate(old)
    assert_equal [ "CI", %w[ read write manage ] ], [ renewed.name, AccessToken.authenticate(secret).granted_scopes ]
  end

  test "it stops when its person is removed, and stays stopped" do
    _record, secret = AccessToken.issue_personal!(@pat, name: "CI", by: @pat)
    @pat.remove!(by: members(:owner))
    assert_nil AccessToken.authenticate(secret)
    @pat.update!(removed_at: nil)
    assert_nil AccessToken.authenticate(secret)
  end

  test "an agent's token is never a person's, nor the other way round" do
    digest = AccessToken.digest_of("cairn_abc")
    AccessToken.create!(member: @pat, name: "x", digest: digest)
    assert_nil AccessToken.authenticate("cairn_abc")
    AccessToken.create!(member: members(:pats_agent), digest: AccessToken.digest_of("cairnp_abc"))
    assert_nil AccessToken.authenticate("cairnp_abc")
  end

  test "an agent's token has write and manage, unless read-only, and never start_agents" do
    agent = members(:pats_agent)
    full = AccessToken.authenticate(AgentToken.issue!(agent))
    assert_equal %w[ read write manage ], full.granted_scopes
    assert_equal %w[ read ], AccessToken.authenticate(AgentToken.issue!(agent, read_only: true)).granted_scopes
  end

  test "an agent starts projects only when its owner allows it, and the owner is on them" do
    agent = members(:pats_agent)
    assert_raises(NotAllowed) { Project.start(by: agent, name: "Mine") }
    assert_raises(NotAllowed) { agent.allow_projects!(true, by: members(:teammate)) }
    agent.allow_projects!(true, by: @pat)

    project = Project.start(by: agent, name: "Mine")
    assert_equal [ agent, @pat ].sort_by(&:id), project.members.sort_by(&:id)
    assert Access.new(agent).see?(project)
    assert_not Access.new(agent).create_folder?

    @pat.remove!(by: members(:owner))
    assert_not Access.new(Member.find(agent.id)).create_project?
  end
end
