# Refuses to write a record while the item it is, or hangs off, is in the
# trash. The database is asked inside the write's own transaction, which holds
# SQLite's write lock, so a copy loaded before someone else trashed the item
# cannot change it. Access#change! refuses first; this holds for every caller.
#
#   trash_guarded :card                   # what it hangs off, by association
#   trash_guarded :card, on: %i[ create ] # only when it is made
#
# Trashable guards the items themselves.
module TrashGuarded
  extend ActiveSupport::Concern

  class_methods do
    def trash_guarded(item, on: %i[ create update destroy ])
      check = -> { refuse_in_trash(public_send(item)) }
      before_create check, prepend: true if on.include?(:create)
      before_update check, prepend: true if on.include?(:update)
      # Deleting the item for good takes what hangs off it along.
      before_destroy check, prepend: true, unless: :destroyed_by_association if on.include?(:destroy)
    end
  end

  private
    def refuse_in_trash(item)
      raise NotAllowed, "that is in the trash" if TrashBin.holds?(item)
    end
end
