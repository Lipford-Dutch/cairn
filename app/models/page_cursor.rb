# The id a page of a feed goes back from, as an address carries it (before=).
# Only a whole number is one: anything else, or part of one, is nil, which is
# the newest page.
module PageCursor
  def self.id(value)
    value.to_i if value.is_a?(Integer) || (value.is_a?(String) && value.match?(/\A[0-9]{1,18}\z/))
  end
end
