# Read-only operational snapshot for the owner's /admin dashboard:
# versions, SQLite database file sizes, Active Storage disk usage, FTS5 search
# index count, SMTP/VAPID status (never secrets), Solid Queue counts with
# graceful fallback, and connector activity.
module Admin
  class OpsSnapshot
    DatabaseInfo = Data.define(:name, :filename, :bytes, :exists)
    StorageInfo = Data.define(:blob_count, :total_bytes)
    SmtpInfo = Data.define(:configured, :host, :from)
    VapidInfo = Data.define(:present)
    JobsInfo = Data.define(:adapter, :solid_queue_available, :pending, :failed)
    ConnectorsInfo = Data.define(:active_count, :last_activity_at)

    def cairn_version
      Cairn::VERSION
    end

    def ruby_version
      RUBY_VERSION
    end

    def rails_version
      Rails.version
    end

    def databases
      @databases ||= begin
        configs = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env)
        entries = configs.map do |cfg|
          path = cfg.database.to_s
          exists = File.file?(path)
          DatabaseInfo.new(
            name: cfg.name.to_s,
            filename: File.basename(path),
            bytes: exists ? File.size(path) : 0,
            exists: exists
          )
        end

        %w[ queue cache cable ].each do |role|
          next if entries.any? { |e| e.name == role }

          path = Cairn::Data.path("#{Rails.env}_#{role}.sqlite3")
          next unless File.file?(path)

          entries << DatabaseInfo.new(
            name: role,
            filename: File.basename(path),
            bytes: File.size(path),
            exists: true
          )
        end

        entries
      end
    end

    def storage
      @storage ||= StorageInfo.new(
        blob_count: ActiveStorage::Blob.count,
        total_bytes: ActiveStorage::Blob.sum(:byte_size).to_i
      )
    end

    def search_indexed_count
      @search_indexed_count ||= SearchEntry.connection.select_value("SELECT COUNT(*) FROM search_entries").to_i
    rescue ActiveRecord::StatementInvalid, SQLite3::Exception
      0
    end

    def smtp
      @smtp ||= if Cairn::Smtp.configured?
        SmtpInfo.new(
          configured: true,
          host: ENV["CAIRN_SMTP_HOST"].to_s.strip,
          from: Cairn::Smtp.from
        )
      else
        SmtpInfo.new(configured: false, host: nil, from: nil)
      end
    end

    def vapid
      @vapid ||= VapidInfo.new(present: File.file?(Cairn::Vapid.path))
    end

    def jobs
      @jobs ||= begin
        adapter = ActiveJob::Base.queue_adapter_name.to_s
        if defined?(SolidQueue::Job) && SolidQueue::Job.table_exists?
          pending = SolidQueue::ReadyExecution.count + SolidQueue::ScheduledExecution.count
          failed = SolidQueue::FailedExecution.count
          JobsInfo.new(adapter: adapter, solid_queue_available: true, pending: pending, failed: failed)
        else
          JobsInfo.new(adapter: adapter, solid_queue_available: false, pending: nil, failed: nil)
        end
      rescue ActiveRecord::StatementInvalid, ActiveRecord::ConnectionNotEstablished, SQLite3::Exception
        JobsInfo.new(adapter: ActiveJob::Base.queue_adapter_name.to_s, solid_queue_available: false, pending: nil, failed: nil)
      end
    end

    def connectors
      @connectors ||= ConnectorsInfo.new(
        active_count: ConnectorToken.active.count,
        last_activity_at: ConnectorToken.active.maximum(:last_used_at)
      )
    end
  end
end
