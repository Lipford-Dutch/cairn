module Cairn
  class AgentApi
    # Checks the shape of what an agent sends, once, for the HTTP API and the
    # MCP tools alike: text must be a string, ids whole numbers, dates
    # YYYY-MM-DD, booleans true or false. Anything else is refused with
    # Invalid naming the field, before a model sees it. Sizes are the models'
    # to check (they apply on the web too).
    module Input
      extend self

      # What a column holds: a larger number is no one's id.
      MAX_ID = 2**63 - 1
      ID = /\A[0-9]{1,18}\z/
      INTEGER = /\A-?[0-9]+\z/
      DATE = /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/

      def text(name, value, required: false)
        return refuse(name, "is required") if required && value.nil?
        return if value.nil?

        value.is_a?(String) ? value : refuse(name, "must be text")
      end

      def id(name, value, required: false)
        return refuse(name, "is required") if required && blank_scalar?(value)
        return if blank_scalar?(value)

        case value
        when Integer then value.between?(1, MAX_ID) ? value : refuse(name, "must be a whole-number id")
        when String then value.match?(ID) && value.to_i.positive? ? value.to_i : refuse(name, "must be a whole-number id")
        else refuse(name, "must be a whole-number id")
        end
      end

      def ids(name, value)
        refuse(name, "must be a list of ids") unless value.is_a?(Array)
        value.map { |item| item.is_a?(Integer) || item.is_a?(String) ? id(name, item, required: true) : refuse(name, "must be a list of ids") }
      end

      # A place in a list: 0 or more.
      def position(name, value)
        return if value.nil?

        number = value.is_a?(String) && value.match?(ID) ? value.to_i : value
        number.is_a?(Integer) && !number.negative? ? number : refuse(name, "must be a whole number, 0 for the top")
      end

      # A date, or nil (or "") to clear it.
      def date(name, value)
        return if value.nil? || value == ""
        return refuse(name, "must be a date as YYYY-MM-DD") unless value.is_a?(String) && value.match?(DATE)

        Date.iso8601(value).iso8601
      rescue Date::Error
        refuse(name, "must be a real date as YYYY-MM-DD")
      end

      # A date and time, as ISO 8601: one with no offset is in Cairn's time
      # zone, and a date alone is its midnight there. nil (or "") clears it.
      def time(name, value, required: false)
        return refuse(name, "is required") if required && blank_scalar?(value)
        return if blank_scalar?(value)
        return refuse(name, "must be a date and time like 2026-12-25T09:30") unless value.is_a?(String) && value.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}/)

        Time.zone.iso8601(value)
      rescue ArgumentError
        refuse(name, "must be a real date and time like 2026-12-25T09:30")
      end

      # A whole number, negative or not: a JSON number, or its digits unless
      # strings: false. With cap:, a larger one of any size is taken as cap;
      # without, it must fit in 32 bits.
      def integer(name, value, required: false, min: nil, cap: nil, strings: true)
        return refuse(name, "is required") if required && blank_scalar?(value)
        return if blank_scalar?(value)

        number = strings && value.is_a?(String) && value.match?(INTEGER) ? value.to_i : value
        return refuse(name, "must be a whole number") unless number.is_a?(Integer)
        return refuse(name, "must be #{min} or more") if min && number < min
        return [ number, cap ].min if cap
        return refuse(name, "must be a whole number that fits in 32 bits") unless number.abs < 2**31

        number
      end

      def boolean(name, value)
        case value
        when nil then nil
        when true, "true" then true
        when false, "false" then false
        else refuse(name, "must be true or false")
        end
      end

      def choice(name, value, choices)
        return if value.nil? || value == ""

        value.is_a?(String) && value.in?(choices) ? value : refuse(name, "must be one of #{choices.join(", ")}")
      end

      private
        def blank_scalar?(value)
          value.nil? || value == ""
        end

        def refuse(name, message)
          raise Invalid, "#{name} #{message}"
        end
    end
  end
end
