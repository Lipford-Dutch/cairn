# A longer document on a project, for things that last: specs, decisions,
# how-tos. Notes keep the order the project's members give them. In Docs &
# Files (v0.3) a note is a doc: it may sit in a folder, and a published
# note keeps its earlier versions (Note::History).
class Note < ApplicationRecord
  include Writing, Note::Ordering
  include Writing::Activity
  include Searchable
  include Reactable, Subscribable, Shareable
  include VaultItem, Note::History
  include Backlinkable
  include Trashable
end
