# Empties the install, as on a first run, children before parents.
module InstallTestHelper
  def empty_install
    [ Notification, NotificationPreference, PushSubscription ].each(&:delete_all)
    [ Event, Mention, Comment, ActionText::RichText, Step, CardAssignment, Card, Column, Board ].each(&:delete_all)
    [ Todo::Assignment, Todo, TodoList ].each(&:delete_all)
    [ CheckInAnswer, CheckInParticipant, CheckIn ].each(&:delete_all)
    [ Message, Note, Pin, Membership, Project, Session, Invitation, AgentToken, Member ].each(&:delete_all)
  end
end
