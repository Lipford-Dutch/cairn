# The search index entry is rewritten whenever the item is saved and
# removed when it is destroyed, in the same transaction, so the index never
# holds text the item no longer has.
module Searchable
  extend ActiveSupport::Concern

  included do
    after_save { SearchEntry.refresh(self) }
    after_destroy { SearchEntry.remove(self) }
  end
end
