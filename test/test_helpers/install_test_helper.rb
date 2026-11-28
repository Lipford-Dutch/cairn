# Empties the install, as on a first run, children before parents.
module InstallTestHelper
  def empty_install
    [ ActionText::RichText, Message, Note, Pin, Membership, Project, Session, Invitation, Member ].each(&:delete_all)
  end
end
