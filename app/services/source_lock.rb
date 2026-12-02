# frozen_string_literal: true

class SourceLock
  GENERATION = "source_generation"

  def self.generation(project_id)
    Setting.where(project_id: project_id, key: GENERATION).pick(:value)
  end

  def self.invalidate(project)
    project.set_setting(GENERATION, SecureRandom.uuid)
  end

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
