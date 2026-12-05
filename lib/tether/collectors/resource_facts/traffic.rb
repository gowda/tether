# frozen_string_literal: true

module Tether
  module Collectors
    class ResourceFacts
      # Facts about what carries and watches traffic: target groups, listener
      # rules, CloudFront distributions and alarms.
      module Traffic
        private

        def target_groups
          regions("elasticloadbalancing:targetgroup").each do |region|
            client(:elb, region).describe_target_groups.flat_map(&:target_groups).each do |group|
              add(group.target_group_arn, protocol: group.protocol, port: group.port, target_type: group.target_type,
                                          health_path: group.health_check_path,
                                          load_balancers: group.load_balancer_arns)
            end
          end
        end

        def listener_rules
          of_type("elasticloadbalancing:listener-rule/app").group_by { |r| r["region"] }.each do |region, rules|
            elb = client(:elb, region)
            rules.map { |r| r["arn"] }.each_slice(20) do |arns|
              elb.describe_rules(rule_arns: arns).rules.each { |rule| add(rule.rule_arn, rule_facts(rule)) }
            end
          end
        end

        def rule_facts(rule)
          { hosts: condition_values(rule, :host_header_config), paths: condition_values(rule, :path_pattern_config),
            priority: rule.priority, action: rule.actions.first&.type,
            forward_to: rule_action(rule, "forward")&.target_group_arn,
            redirect_to: rule_action(rule, "redirect")&.redirect_config&.host }
        end

        def condition_values(rule, config)
          rule.conditions.flat_map { |condition| condition.public_send(config)&.values || [] }
        end

        def rule_action(rule, type)
          rule.actions.find { |action| action.type == type }
        end

        def distributions
          return if of_type("cloudfront:distribution").empty?

          client(:cloudfront, GLOBAL).list_distributions.flat_map { |page| page.distribution_list.items || [] }
                                     .each { |distribution| add(distribution.arn, distribution_facts(distribution)) }
        end

        def distribution_facts(distribution)
          origins = distribution.origins.items || []
          { aliases: distribution.aliases.items || [], domain: distribution.domain_name,
            comment: text(distribution.comment), origins: origins.map(&:domain_name), enabled: distribution.enabled,
            origin_access: origin_access(origins) }
        end

        # The IDs of the origin access controls and identities of the origins.
        def origin_access(origins)
          controls = origins.filter_map { |origin| text(origin.origin_access_control_id) }
          identities = origins.filter_map { |origin| text(origin.s3_origin_config&.origin_access_identity) }
          controls + identities.map { |identity| identity.split("/").last }
        end

        # The resource each alarm watches, from its metric's dimensions.
        def alarms
          regions("cloudwatch:alarm").each do |region|
            client(:cloudwatch, region).describe_alarms(alarm_types: ["MetricAlarm"]).flat_map(&:metric_alarms)
                                       .each do |alarm|
              add(alarm.alarm_arn, namespace: alarm.namespace, metric: alarm.metric_name,
                                   dimensions: alarm.dimensions.to_h { |d| [d.name, d.value] })
            end
          end
        end
      end
    end
  end
end
