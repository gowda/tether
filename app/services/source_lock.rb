# frozen_string_literal: true

class SourceLock
  def self.synchronize(project_id)
    # A session lock leaves the job's progress commits visible while it holds the lock.
    key = -Integer(project_id)
    ApplicationRecord.with_connection do |connection|
      connection.execute("SELECT pg_advisory_lock(#{key})")
      begin
        yield
      ensure
        connection.execute("SELECT pg_advisory_unlock(#{key})")
      end
    end
  end
end
