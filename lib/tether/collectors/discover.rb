# frozen_string_literal: true

module Tether
  module Collectors
    # Lists every resource of an account through AWS Resource Explorer, and
    # the running tasks of its ECS clusters, and returns them in the discovery
    # contract. It only reads.
    class Discover
      def initialize(client:, sts:, account_id:, progress: nil, ecs_tasks: nil)
        @client = client
        @sts = sts
        @account_id = account_id
        @progress = progress || ->(_line) {}
        @ecs_tasks = ecs_tasks
      end

      def collect(view_arn: nil)
        verify_account
        resources = []
        each_page(view_arn) do |page, number|
          resources.concat(page.resources.map { |r| row(r) })
          @progress.call("page #{number}: #{page.resources.size} resources, #{resources.size} so far")
        end
        resources.concat(running_tasks(resources))
        summarize(resources)
        Discovery.new(account_id: @account_id, collected_at: Time.now.utc.iso8601,
                      source: "resource-explorer-2", resources: resources)
      end

      private

      # Stops before listing anything when the credentials belong to another
      # account, so its resources never land under the wrong name.
      def verify_account
        identity = @sts.get_caller_identity
        if identity.account != @account_id
          raise Error, "credentials are for account #{identity.account} (#{identity.arn}), expected #{@account_id}"
        end

        @progress.call("credentials: #{identity.arn}")
      end

      def running_tasks(resources)
        return [] unless @ecs_tasks

        clusters = resources.select { |r| r["resource_type"] == "ecs:cluster" }.to_h { |row| [row["arn"], row] }
        tasks = @ecs_tasks.collect(clusters.keys) do |arn|
          row = clusters.fetch(arn)
          row["details"] = (row["details"] || {}).merge("tasks_listed" => true)
        end
        @progress.call("ecs: #{tasks.size} running tasks in #{clusters.size} clusters")
        tasks
      end

      def each_page(view_arn)
        next_token = nil
        number = 0
        loop do
          number += 1
          page = @client.list_resources(**{ view_arn: view_arn, max_results: 1000, next_token: next_token }.compact)
          yield page, number
          next_token = page.next_token
          break unless next_token
        end
      end

      def summarize(resources)
        @progress.call("#{resources.size} resources in #{resources.map { |r| r['region'] }.uniq.size} regions")
        counts = resources.map { |r| r["service"].to_s }.tally.sort_by { |service, count| [-count, service] }
        counts.each { |service, count| @progress.call("  #{service.ljust(24)} #{count}") }
      end

      def row(resource)
        {
          "arn" => resource.arn,
          "service" => resource.service,
          "resource_type" => resource.resource_type,
          "region" => resource.region,
          "tags" => tags(resource.properties)
        }
      end

      # Resource Explorer reports tags as a property named "tags" whose data
      # is a list of {"Key", "Value"} pairs.
      def tags(properties)
        property = Array(properties).find { |p| p.name == "tags" }
        return {} unless property && property.data.is_a?(Array)

        property.data.to_h { |pair| [pair["Key"] || pair[:Key], pair["Value"] || pair[:Value]] }
      end
    end
  end
end
