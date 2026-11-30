# Rendering formatted text looks up every file and @mention in it by its
# signed global id, one query each. Attachables.preload(records) loads them
# for a list of records up front (their files from the preloaded embeds,
# their mentioned members in one query) and keeps them for the rest of the
# request, where the locator below finds them. The signed id is still
# verified first; only the lookup after it is skipped.
module Attachables
  def self.preload(records)
    found = Current.attachables ||= {}
    records.filter_map(&:formatted_text).each do |text|
      text.embeds.each { |attachment| found[key(attachment.blob)] = attachment.blob }
    end
    member_ids = Mention.where(source: records).distinct.pluck(:member_id)
    Member.where(id: member_ids).each { |member| found[key(member)] = member } if member_ids.any?
    records
  end

  def self.key(record_or_gid)
    gid = record_or_gid.is_a?(GlobalID) ? record_or_gid : record_or_gid.to_global_id
    "#{gid.model_name}/#{gid.model_id}"
  end

  # Registered for Cairn's global ids in config/initializers/attachables.rb.
  class Locator < GlobalID::Locator::UnscopedLocator
    def locate(gid, options = {})
      Current.attachables&.fetch(Attachables.key(gid), nil) || super
    end
  end
end
