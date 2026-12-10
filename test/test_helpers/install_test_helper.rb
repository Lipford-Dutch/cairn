# Empties the install, as on a first run, children before parents.
module InstallTestHelper
  def empty_install
    [ Notification, NotificationPreference, PushSubscription, Bookmark, PersonalNote ].each(&:delete_all)
    [ WorkRequestLog, WorkRequest, ConnectorToken, AgentStarter ].each(&:delete_all)
    [ HillChartSnapshot, HillChartPoint, ItemLink, GithubLink, Webhook, ShareLink ].each(&:delete_all)
    [ Reaction, Subscription, Ballot, Vote, CardLabel, Label ].each(&:delete_all)
    [ Event, Mention, Comment, ActionText::RichText, Step, CardAssignment, Card, ColumnAutomation, Column, Board ].each(&:delete_all)
    [ Todo::Assignment, Todo, TodoGroup, TodoList ].each(&:delete_all)
    [ CalendarEventAttendee, CalendarEvent, CalendarFeed ].each(&:delete_all)
    [ CheckInAnswer, CheckInParticipant, CheckIn ].each(&:delete_all)
    [ NoteRevision, ProjectFile, ProjectLink, Note, Folder ].each(&:delete_all)
    [ Message, Pin, Membership, Project, ProjectFolder, Session, Invitation, IdempotencyKey, AccessToken, Member ].each(&:delete_all)
  end
end
