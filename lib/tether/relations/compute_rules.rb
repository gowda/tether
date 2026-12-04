# frozen_string_literal: true

module Tether
  class Relations
    # What services, functions and databases own or use: task definitions,
    # log groups, roles, security groups, queues and network interfaces.
    module ComputeRules
      private

      def ecs_service(service)
        details = service["details"] || {}
        arn = service["arn"]
        family = task_family(details["task_definition"])
        own_task_definitions(arn, family)
        Array(details["registries"]).each { |registry| own(arn, registry) }
        names = ["/ecs/#{arn.split('/').last}", ("/ecs/#{family}" if family)]
        log_groups(service, names).each { |group| own(arn, group) }
        claim_all(arn, Array(details["target_groups"]) + group_arns(service, details["security_groups"]))
      end

      # Every revision of the service's task definition family.
      def own_task_definitions(service_arn, family)
        return unless family

        location = service_arn.split(":", 6).first(5)
        of_type("ecs:task-definition").each do |definition|
          arn = definition["arn"]
          next unless arn.split(":", 6).first(5) == location && task_family(arn) == family

          claim(service_arn, arn)
        end
      end

      def task_family(reference)
        reference.to_s.split("/").last.to_s.split(":").first
      end

      def lambda_function(function)
        details = function["details"] || {}
        arn = function["arn"]
        @rows.each { |row| own(arn, row["arn"]) if row["arn"].start_with?("#{arn}:") }
        log_groups(function, ["/aws/lambda/#{arn.split(':').last}"]).each { |group| own(arn, group) }
        claim(arn, details["role"])
        claim_all(arn, group_arns(function, details["security_groups"]))
        lambda_triggers(arn, details)
      end

      def lambda_triggers(arn, details)
        Array(details["event_sources"]).each { |source| connect(source, arn, "event source") }
        Array(details["invoked_by"]).each { |caller| connect(caller["source"], arn, "invokes") if caller["source"] }
      end

      def database(database)
        claim_all(database["arn"], group_arns(database, database.dig("details", "security_groups")))
      end

      def queue(queue)
        claim(queue["arn"], queue.dig("details", "dead_letter_queue"))
      end

      def security_group_rule(rule)
        own(group_arn(rule, rule.dig("details", "group")), rule["arn"])
      end

      # "ELB app/shop-alb/0123" belongs to that load balancer;
      # "AWS Lambda VPC ENI-shop-worker-..." to that function.
      def network_interface(eni)
        description = eni.dig("details", "description").to_s
        if (lb = description[%r{\AELB (\S+/\S+/\S+)\z}, 1])
          own("arn:aws:elasticloadbalancing:#{location(eni)}:loadbalancer/#{lb}", eni["arn"])
        elsif description.start_with?("AWS Lambda VPC ENI-")
          function = of_type("lambda:function").find do |f|
            description.start_with?("AWS Lambda VPC ENI-#{f['arn'].split(':').last}-")
          end
          own(function["arn"], eni["arn"]) if function
        end
      end

      # A database is used by whoever owns or uses the security groups its own
      # security groups admit.
      def database_users
        of_type("rds:db").each do |database|
          admitted = group_arns(database, database.dig("details", "security_groups")).flat_map do |group|
            ingress = Array(@by_arn.dig(group, "details", "ingress"))
            group_arns(database, ingress.flat_map { |rule| Array(rule["sources"]) })
          end
          admitted.flat_map { |group| claimants(group) }.uniq.each { |user| @uses << [user, database["arn"]] }
        end
      end

      def claimants(group)
        [@owner[group], *@uses.select { |_, part| part == group }.map(&:first)].compact
      end
    end
  end
end
