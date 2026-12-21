require "test_helper"

# bin/cairn user, run in-process. scripts/accept.sh runs the real command.
class CairnUserCommandTest < ActiveSupport::TestCase
  def run_user(*argv, stdin: "")
    out, err = StringIO.new, StringIO.new
    status = Cairn::UserCommand.new(argv, stdin: StringIO.new(stdin), stdout: out, stderr: err).run
    [ status, out.string, err.string ]
  end

  test "user add on a new install creates the owner, reading the password from stdin" do
    empty_install

    status, out, _ = run_user("add", "--name", "Head Less", "--email", "Head@Example.com", stdin: "secretpass\n")
    assert_equal 0, status
    assert_match(/as the owner/, out)
    owner = Member.sole
    assert owner.owner?
    assert_equal "head@example.com", owner.email_address
    assert owner.authenticate("secretpass")
  end

  test "user add after the owner adds a plain member" do
    status, out, _ = run_user("add", "--name", "Later", "--email", "later@example.com", stdin: "secretpass\n")
    assert_equal 0, status
    assert_no_match(/owner/, out)
    assert_not Member.find_by!(email_address: "later@example.com").owner?
  end

  test "user add reports invalid details" do
    status, _, err = run_user("add", "--name", "Short", "--email", "short@example.com", stdin: "short\n")
    assert_equal 1, status
    assert_match(/too short/, err)
  end

  test "user add without its options prints usage" do
    status, _, err = run_user("add", "--name", "Only")
    assert_equal 2, status
    assert_match(/Usage:/, err)
  end

  test "user list shows members and flags" do
    status, out, _ = run_user("list")
    assert_equal 0, status
    assert_match(/Olive Owner\towner@example.com\towner/, out)
    assert_match(/Rory Removed\trory@example.com\tremoved/, out)
  end

  test "user passwd sets the password and ends sessions" do
    pat = members(:person)
    pat.sessions.create!
    status, _, _ = run_user("passwd", "--email", "PAT@example.com", stdin: "replaced1\n")
    assert_equal 0, status
    assert pat.reload.authenticate("replaced1")
    assert_empty pat.sessions

    assert_equal 1, run_user("passwd", "--email", "pat@example.com", stdin: "\n").first
    assert_equal 1, run_user("passwd", "--email", "nobody@example.com", stdin: "whatever1\n").first
  end

  test "user restore lets a removed person sign in again" do
    status, out, _ = run_user("restore", "--email", "Rory@Example.com")
    assert_equal 0, status
    assert_match(/Restored Rory Removed <rory@example.com>/, out)
    assert members(:removed).reload.active?
  end

  test "user restore refuses an active or unknown person, and needs --email" do
    status, _, err = run_user("restore", "--email", "pat@example.com")
    assert_equal 1, status
    assert_match(/is not removed/, err)

    status, _, err = run_user("restore", "--email", "nobody@example.com")
    assert_equal 1, status
    assert_match(/no person/, err)

    status, _, err = run_user("restore")
    assert_equal 2, status
    assert_match(/user restore --email/, err)
  end
  test "user owner hands ownership over from the server; the old owner stays a member on every project" do
    status, out, _ = run_user("owner", "--email", "PAT@example.com")
    assert_equal 0, status
    assert_match(/Pat Person <pat@example.com> is now the owner; Olive Owner is a member/, out)
    assert members(:person).reload.owner?
    assert_not members(:owner).reload.owner?
    assert Access.new(members(:owner)).team_on?(projects(:beta))
  end

  test "user owner refuses the owner, a stranger, a removed person and leaves things as they were" do
    assert_equal 1, run_user("owner", "--email", "owner@example.com")[0]
    assert_equal 1, run_user("owner", "--email", "nobody@example.com")[0]
    status, _, err = run_user("owner", "--email", "rory@example.com")
    assert_equal 1, status
    assert_match(/cannot be the owner/, err)
    assert_equal 2, run_user("owner")[0]
    assert members(:owner).reload.owner?
  end
end
