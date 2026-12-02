# frozen_string_literal: true

module Tether
  module Collectors
    class ResourceFacts
      # Facts about what runs: ECS services, Lambda functions, databases,
      # queues and IAM roles.
      module Compute
        private

        def ecs_services
          of_type("ecs:cluster").each do |cluster|
            ecs = client(:ecs, cluster["region"])
            ecs.list_services(cluster: cluster["arn"]).flat_map(&:service_arns).each_slice(10) do |slice|
              ecs.describe_services(cluster: cluster["arn"], services: slice).services.each do |service|
                add(service.service_arn, ecs_service_facts(cluster["arn"].split("/").last, service))
                link_ecs_service(service)
              end
            end
          end
        end

        def ecs_service_facts(cluster, service)
          { cluster: cluster, desired: service.desired_count, running: service.running_count,
            launch_type: service.launch_type, task_definition: service.task_definition.split("/").last,
            task_definition_arn: service.task_definition,
            security_groups: service.network_configuration&.awsvpc_configuration&.security_groups || [],
            registries: service.service_registries.map(&:registry_arn),
            target_groups: service.load_balancers.filter_map(&:target_group_arn) }
        end

        # Its Cloud Map services and target groups learn the service's name.
        def link_ecs_service(service)
          service.service_registries.each { |registry| add(registry.registry_arn, service: service.service_name) }
          service.load_balancers.each do |lb|
            add(lb.target_group_arn, service: service.service_name) if lb.target_group_arn
          end
        end

        def functions
          regions("lambda:function").each do |region|
            client(:lambda, region).list_functions.flat_map(&:functions).each do |f|
              add(f.function_arn, runtime: f.runtime || f.package_type, memory: f.memory_size, timeout: f.timeout,
                                  description: text(f.description), role: f.role,
                                  security_groups: f.vpc_config&.security_group_ids || [])
            end
          end
        end

        # What invokes each function: the queues and streams it reads, and the
        # services its resource policy lets call it.
        def lambda_triggers
          of_type("lambda:function").group_by { |r| r["region"] }.each do |region, functions|
            lambda = client(:lambda, region)
            sources = lambda.list_event_source_mappings.flat_map(&:event_source_mappings)
                            .group_by { |m| m.function_arn.sub(/:\d+\z|:\$LATEST\z/, "") }
            functions.each do |function|
              add(function["arn"], event_sources: Array(sources[function["arn"]]).map(&:event_source_arn),
                                   invoked_by: invokers(lambda, function["arn"]))
            end
          end
        end

        def invokers(lambda, arn)
          policy = JSON.parse(lambda.get_policy(function_name: arn).policy)
          Array(policy["Statement"]).map do |statement|
            principal = statement["Principal"]
            service = principal.is_a?(Hash) ? Array(principal["Service"] || principal["AWS"]).first : principal
            { "service" => service.to_s.sub(".amazonaws.com", ""),
              "source" => statement.dig("Condition", "ArnLike", "AWS:SourceArn") ||
                statement.dig("Condition", "ArnEquals", "AWS:SourceArn") }
          end
        rescue Aws::Lambda::Errors::ResourceNotFoundException
          []
        end

        def databases
          regions("rds:db").each do |region|
            client(:rds, region).describe_db_instances.flat_map(&:db_instances).each do |db|
              add(db.db_instance_arn, engine: db.engine, version: db.engine_version, size: db.db_instance_class,
                                      endpoint: db.endpoint&.address,
                                      security_groups: db.vpc_security_groups.map(&:vpc_security_group_id))
            end
          end
        end

        def queues
          of_type("sqs:queue").each do |queue|
            _, _, _, region, account, name = queue["arn"].split(":", 6)
            url = "https://sqs.#{region}.amazonaws.com/#{account}/#{name}"
            attributes = client(:sqs, region).get_queue_attributes(queue_url: url, attribute_names: ["All"]).attributes
            redrive = attributes["RedrivePolicy"] && JSON.parse(attributes["RedrivePolicy"])
            add(queue["arn"], fifo: attributes["FifoQueue"] == "true",
                              dead_letter_queue: redrive&.dig("deadLetterTargetArn"),
                              max_receives: redrive&.dig("maxReceiveCount"),
                              retention_days: attributes["MessageRetentionPeriod"].to_i / 86_400)
          end
        end

        def roles
          return if of_type("iam:role").empty?

          client(:iam, GLOBAL).list_roles.flat_map(&:roles).each do |role|
            add(role.arn, description: text(role.description), assumed_by: trusted_principals(role))
          end
        end

        def trusted_principals(role)
          trust = begin
            JSON.parse(CGI.unescape(role.assume_role_policy_document.to_s))
          rescue StandardError
            {}
          end
          Array(trust["Statement"]).flat_map do |statement|
            principal = statement["Principal"]
            principal.is_a?(Hash) ? principal.values.flatten : Array(principal)
          end.uniq
        end
      end
    end
  end
end
