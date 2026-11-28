require "test_helper"

class MemberTest < ActiveSupport::TestCase
  def attrs(overrides = {})
    { name: "New Person", email_address: "new@example.com", password: "longenough", password_confirmation: "longenough" }.merge(overrides)
  end

  def empty_install
    Session.delete_all
    Invitation.delete_all
    Member.delete_all
  end

  test "normalizes email and name" do
    member = Member.new(name: "  Ada   Lovelace ", email_address: " ADA@EXAMPLE.COM ")
    assert_equal "ada@example.com", member.email_address
    assert_equal "Ada Lovelace", member.name
  end

  test "a new member is a person from the start" do
    member = Member.create!(attrs)
    assert member.person?
    assert_equal "person", member.kind
  end

  test "requires a name, a valid unique email and an 8 character password" do
    assert_not Member.new(attrs(name: " ")).valid?
    assert_not Member.new(attrs(email_address: "not-an-email")).valid?
    assert_not Member.new(attrs(email_address: "PAT@example.com")).valid?
    assert_not Member.new(attrs(password: "short", password_confirmation: "short")).valid?
    assert Member.new(attrs).valid?
  end

  test "first run creates the owner, once" do
    empty_install
    assert Member.first_run?

    owner = Member.create_owner!(attrs)
    assert owner.owner?
    assert_not Member.first_run?
    assert_raises(Member::AlreadySetUp) { Member.create_owner!(attrs(email_address: "second@example.com")) }
    assert_equal 1, Member.count
  end

  test "add! makes the owner on a new install and a plain member after" do
    empty_install
    assert Member.add!(attrs).owner?
    assert_not Member.add!(attrs(email_address: "two@example.com")).owner?
  end

  test "sign_in accepts the right password and refuses removed members" do
    assert_equal members(:person), Member.sign_in(email_address: "PAT@example.com", password: "password123")
    assert_nil Member.sign_in(email_address: "pat@example.com", password: "wrong")
    assert_nil Member.sign_in(email_address: "rory@example.com", password: "password123")
    assert_nil Member.sign_in(email_address: "nobody@example.com", password: "password123")
  end

  test "change_password checks the current one and signs out other sessions" do
    member = members(:person)
    kept = member.sessions.create!
    other = member.sessions.create!

    assert_not member.change_password(current: "wrong", password: "brandnew1", password_confirmation: "brandnew1", keep: kept)
    assert member.errors.key?(:password_challenge)
    assert Session.exists?(other.id)

    assert member.reload.change_password(current: "password123", password: "brandnew1", password_confirmation: "brandnew1", keep: kept)
    assert member.reload.authenticate("brandnew1")
    assert Session.exists?(kept.id)
    assert_not Session.exists?(other.id)
  end

  test "the owner removes a member, who loses their sessions" do
    person = members(:person)
    person.sessions.create!

    person.remove!(by: members(:owner))
    assert_not person.reload.active?
    assert_empty person.sessions
    assert_not_includes Member.active, person
  end

  test "only the owner removes, and never themselves" do
    assert_raises(NotAllowed) { members(:owner).remove!(by: members(:person)) }
    assert_raises(NotAllowed) { members(:owner).remove!(by: members(:owner)) }
    assert_raises(NotAllowed) { members(:removed).remove!(by: members(:owner)) }
    assert members(:owner).reload.active?
  end
end
