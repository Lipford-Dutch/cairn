require "test_helper"

# bin/pmb user, run in-process. scripts/accept.sh runs the real command.
class PmbUserCommandTest < ActiveSupport::TestCase
  def run_user(*argv, stdin: "")
    out, err = StringIO.new, StringIO.new
    status = Pmb::UserCommand.new(argv, stdin: StringIO.new(stdin), stdout: out, stderr: err).run
    [ status, out.string, err.string ]
  end

  test "user add on a new install creates the owner, reading the password from stdin" do
    Session.delete_all
    Invitation.delete_all
    Member.delete_all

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
end
