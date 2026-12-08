# A longer document on a project, for things that last: specs, decisions,
# how-tos. Notes keep the order the project's members give them.
class Note < ApplicationRecord
  include Writing, Note::Ordering
  include Writing::Activity
  include Searchable
  include Reactable, Subscribable
end
