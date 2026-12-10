module Cairn
  class Operation
    # How an operations/ module declares its operations: `operation` and the
    # shapes of parameters.
    module Catalog
      LOCK_VERSION = { type: "integer", description: "The lock_version you read; the change is refused if it has changed since" }.freeze

      def operations
        @operations ||= []
      end

      private
        def operation(name, description, **options, &run)
          operations << Operation.new(name, description, **options, &run)
        end

        def id(description, required: false)
          { type: "integer", description: description, required: required }
        end

        def id!(description)
          id(description, required: true)
        end

        # An id, or null to take it off.
        def id_or_none(description)
          { type: %w[ integer null ], description: description }
        end

        def text(description, required: false)
          { type: "string", description: description, required: required }
        end

        def text!(description)
          text(description, required: true)
        end

        def date(description)
          { type: "string", description: "#{description}, as YYYY-MM-DD" }
        end

        def flag(description)
          { type: "boolean", description: description }
        end

        def whole(description, **limits)
          { type: "integer", description: description, **limits }
        end

        def ids(description, required: false)
          { type: "array", items: { type: "integer" }, description: description, required: required }
        end

        def choice(values, description, required: false)
          { type: "string", enum: values, description: description, required: required }
        end
    end
  end
end
