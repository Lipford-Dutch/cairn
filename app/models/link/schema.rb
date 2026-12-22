require "json_schemer"

# Checks a Link v1 document against its JSON Schema, from the copy of the
# link-protocol contract in config/link_v1/schemas (draft 2020-12).
#
#   Link::Schema.valid?("pair-request", body)
#   Link::Schema.errors("connection", document)  # => [ "sentence", ... ]
module Link::Schema
  DIR = Rails.root.join("config/link_v1/schemas")
  # A JSONSchemer schema resolves its $refs as it is first used, and two
  # threads doing that at once can leave it wrong for good: one at a time.
  LOCK = Monitor.new

  module_function

  def valid?(name, document)
    errors(name, document).empty?
  end

  # Up to three short sentences on what is wrong, for an invalid_request message.
  def errors(name, document)
    found = LOCK.synchronize { schemer(name).validate(document).first(3) }.map { |error| error["error"].to_s.truncate(150) }
    found.empty? ? rule_errors(document) : found
  end

  # Rules the spec states that JSON Schema cannot: done never exceeds total,
  # and a preview answers the ref it was asked about.
  def rule_errors(document)
    errors = []
    visit = lambda do |node|
      case node
      when Hash
        if node.keys.sort == %w[ done total ] && node.values.all?(Integer) && node["done"] > node["total"]
          errors << "progress done exceeds total"
        end
        node.each_value { |value| visit.(value) }
      when Array then node.each { |value| visit.(value) }
      end
    end
    visit.(document)
    Array(document["previews"]).each do |item|
      ref, preview = item["ref"] || {}, item["preview"]
      next unless preview.is_a?(Hash)
      errors << "a preview does not match its ref" if ref.key?("type") && [ ref["type"], ref["id"] ] != [ preview["type"], preview["id"] ]
      errors << "a preview does not match its ref" if ref.key?("url") && ref["url"] != preview["url"]
    end if document.is_a?(Hash)
    errors
  end

  def schemer(name)
    @schemers ||= {}
    @schemers[name] ||= JSONSchemer.schema(load(name), ref_resolver: method(:resolve), regexp_resolver: "ecma", format: true)
  end

  def load(name)
    JSON.parse(DIR.join("#{name}.schema.json").read)
  end

  # Every $ref names a sibling schema file by its URL; read it from disk, never the network.
  def resolve(uri)
    file = File.basename(uri.path.to_s)
    raise ArgumentError, "unknown schema #{uri}" unless file.match?(/\A[a-z0-9-]+\.schema\.json\z/) && DIR.join(file).file?

    JSON.parse(DIR.join(file).read)
  end
end
