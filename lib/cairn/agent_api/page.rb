module Cairn
  class AgentApi
    # One page of a list: { data: [...], next_cursor: "..." }, with a null
    # next_cursor on the last page. The cursor stands for the last record of
    # the page before; send it back as cursor to go on.
    module Page
      extend self

      SIZE = 50
      MAX = 200

      # scope is a relation; order is :asc or :desc by id. keep, when given,
      # drops records the member may not see (so a page can come up short).
      def of(scope, limit: nil, cursor: nil, order: :asc, keep: nil)
        limit = Input.integer("limit", limit, min: 1, cap: MAX) || SIZE
        id = read(cursor)
        column = scope.klass.arel_table[:id]
        scope = scope.where(order == :asc ? column.gt(id) : column.lt(id)) if id
        rows = scope.reorder(column.public_send(order)).limit(limit + 1).to_a
        page = rows.first(limit)
        more = rows.size > limit
        page.select! { |record| keep.call(record) } if keep
        last = rows[limit - 1]
        { data: page.map { |record| yield record }, next_cursor: (write(last.id) if more) }
      end

      private
        def write(id)
          Base64.urlsafe_encode64("id:#{id}", padding: false)
        end

        def read(cursor)
          return if cursor.nil? || cursor == ""

          id = Base64.urlsafe_decode64(cursor)[/\Aid:([0-9]{1,18})\z/, 1] if cursor.is_a?(String)
          id&.to_i or raise Invalid, "cursor is not one this list gave"
        rescue ArgumentError
          raise Invalid, "cursor is not one this list gave"
        end
    end
  end
end
