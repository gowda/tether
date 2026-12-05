# frozen_string_literal: true

module Tether
  module Collectors
    # Reads every *.tfstate object in the state bucket of an account and
    # stores one row per managed resource instance.
    class State
      Result = Struct.new(:state_files, :resources, :skipped, :without_environment, keyword_init: true)

      # A state file whose environment nothing names.
      class MissingEnvironment < Error; end

      def initialize(config:, store:, s3_client:)
        @config = config
        @store = store
        @s3 = s3_client
      end

      def collect(account)
        raise Error, "account #{account.name} has no state_bucket" unless account.state_bucket

        result = Result.new(state_files: 0, resources: 0, skipped: [], without_environment: [])
        keys = state_keys(account.state_bucket)
        keys.each { |key| collect_key(account, key, result) }
        @store.prune_state(account.name, keys)
        result
      end

      # Stores one state file that was read elsewhere, such as a local copy.
      # The key decides the repository and the environment, as in the bucket.
      def load(account, key, json)
        index_entries(account, key) { StateFile.parse(json) }
      end

      def load_entries(account, key, entries)
        index_entries(account, key) { entries }
      end

      private

      def index_entries(account, key)
        environment = @config.environment_for_state_key(key, account)
        raise MissingEnvironment, "#{key} has no environment" if environment.to_s.empty?

        entries = yield
        @store.replace_state(account.name, key, entries.map { |entry| row(key, environment, entry) })
        entries.count(&:managed?)
      end

      def collect_key(account, key, result)
        result.resources += load(account, key, @s3.get_object(bucket: account.state_bucket, key: key).body.read)
        result.state_files += 1
      rescue MissingEnvironment
        result.without_environment << key
      rescue Error, JSON::ParserError => e
        result.skipped << "#{key}: #{e.message}"
      end

      def state_keys(bucket)
        keys = []
        @s3.list_objects_v2(bucket: bucket).each_page do |page|
          keys.concat(page.contents.map(&:key).select { |key| key.end_with?(".tfstate") })
        end
        keys
      end

      def row(key, environment, entry)
        {
          repository: @config.repository_for_state_key(key),
          environment: environment,
          address: entry.address,
          type: entry.type,
          resource_id: entry.resource_id,
          arn: entry.arn,
          tags: entry.tags,
          mode: entry.mode,
          attributes: entry.attributes
        }
      end
    end
  end
end
