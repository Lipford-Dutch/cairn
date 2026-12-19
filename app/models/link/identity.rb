# This install's Link v1 identity (SPEC §4): an opaque instance_id made once,
# never from a host name, workspace or person, and kept in the database so it
# survives a restore and a change of domain.
class Link::Identity < ApplicationRecord
  def self.instance_id
    (first || create_first).instance_id
  end

  def self.create_first
    create!(instance_id: "inst_" + SecureRandom.alphanumeric(26))
  rescue ActiveRecord::RecordNotUnique
    first!
  end
  private_class_method :create_first
end
