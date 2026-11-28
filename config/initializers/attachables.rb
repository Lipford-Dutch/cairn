# Look up files and mentions preloaded for the request before asking the
# database (see app/models/attachables.rb).
Rails.application.config.after_initialize do
  GlobalID::Locator.use GlobalID.app, Attachables::Locator.new
end
