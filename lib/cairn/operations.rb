module Cairn
  # The catalog of everything a member can do through a token, a person's or
  # an agent's. Each module under operations/ declares some (see Catalog and
  # Cairn::Operation). test/integration/operations_parity_test.rb fails when a
  # web route that writes is neither covered by an operation nor listed in
  # Exemptions with why.
  module Operations
    def self.all
      @all ||= [ Reading, Projects, Boards, Cards, Todos, Writings, Docs, Calendar, Conversation, Trash, Work ].flat_map(&:operations).freeze
    end

    def self.find(name)
      @by_name ||= all.index_by(&:name)
      @by_name.fetch(name)
    end
  end
end
