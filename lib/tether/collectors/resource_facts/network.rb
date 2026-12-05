# frozen_string_literal: true

module Tether
  module Collectors
    class ResourceFacts
      # Facts about names and the network: Cloud Map, Route 53, security
      # groups and their rules, network interfaces.
      module Network
        private

        def service_discovery
          regions("servicediscovery:service").each do |region|
            sd = client(:servicediscovery, region)
            namespaces = sd.list_namespaces.flat_map(&:namespaces).to_h { |n| [n.id, n] }
            sd.list_services.flat_map(&:services).each do |service|
              discovered_service(service, namespaces[sd.get_service(id: service.id).service.namespace_id])
            end
          end
        end

        def discovered_service(service, namespace)
          add(service.arn, name: service.name, namespace: namespace&.name, namespace_type: namespace&.type,
                           dns_name: [service.name, namespace&.name].compact.join("."))
        end

        def hosted_zones
          return if of_type("route53:hostedzone").empty?

          client(:route53, GLOBAL).list_hosted_zones.flat_map(&:hosted_zones).each do |zone|
            add("arn:aws:route53:::hostedzone/#{zone.id.split('/').last}",
                domain: zone.name.delete_suffix("."), private: zone.config&.private_zone,
                records: zone.resource_record_set_count, comment: text(zone.config&.comment))
          end
        end

        def health_checks
          return if of_type("route53:healthcheck").empty?

          client(:route53, GLOBAL).list_health_checks.flat_map(&:health_checks).each do |check|
            config = check.health_check_config
            add("arn:aws:route53:::healthcheck/#{check.id}",
                check_type: config.type, domain: config.fully_qualified_domain_name || config.ip_address,
                port: config.port, path: config.resource_path)
          end
        end

        def security_groups
          regions("ec2:security-group").each do |region|
            client(:ec2, region).describe_security_groups.flat_map(&:security_groups).each do |group|
              ingress = group.ip_permissions.map { |p| permission(p) }
              add(security_group_arn(group, region), name: group.group_name, description: group.description,
                                                     vpc: group.vpc_id, ingress: ingress)
            end
          end
        end

        def security_group_rules
          regions("ec2:security-group-rule").each do |region|
            client(:ec2, region).describe_security_group_rules.flat_map(&:security_group_rules).each do |rule|
              arn = "arn:aws:ec2:#{region}:#{rule.group_owner_id}:security-group-rule/#{rule.security_group_rule_id}"
              add(arn, group: rule.group_id, egress: rule.is_egress, protocol: rule.ip_protocol,
                       from_port: rule.from_port, to_port: rule.to_port, source: rule_source(rule),
                       description: text(rule.description))
            end
          end
        end

        def rule_source(rule)
          rule.cidr_ipv_4 || rule.cidr_ipv_6 || rule.referenced_group_info&.group_id || rule.prefix_list_id
        end

        def network_interfaces
          regions("ec2:network-interface").each do |region|
            client(:ec2, region).describe_network_interfaces.flat_map(&:network_interfaces).each do |eni|
              arn = "arn:aws:ec2:#{region}:#{eni.owner_id}:network-interface/#{eni.network_interface_id}"
              add(arn, description: text(eni.description), interface_type: eni.interface_type,
                       requester: eni.requester_id, private_ip: eni.private_ip_address, status: eni.status)
            end
          end
        end

        # An ECS service names its security groups by ID; the row needs their
        # names and ARNs to link them.
        def name_security_groups
          groups = of_type("ec2:security-group").to_h { |r| [r["arn"].split("/").last, r] }
          of_type("ecs:service").each do |service|
            ids = Array(service.dig("details", "security_groups"))
            next if ids.empty?

            refs = ids.map do |id|
              group = groups[id]
              { "id" => id, "arn" => group&.dig("arn"), "name" => group&.dig("details", "name") || id }
            end
            add(service["arn"], security_group_refs: refs)
          end
        end

        def security_group_arn(group, region)
          "arn:aws:ec2:#{region}:#{group.owner_id}:security-group/#{group.group_id}"
        end

        def permission(perm)
          ipv6 = Array(perm.ipv_6_ranges).map { |range| range["cidr_ipv_6"] }
          sources = Array(perm.ip_ranges).map(&:cidr_ip) + ipv6 +
                    Array(perm.user_id_group_pairs).map(&:group_id) + Array(perm.prefix_list_ids).map(&:prefix_list_id)
          { "protocol" => perm.ip_protocol, "from_port" => perm.from_port, "to_port" => perm.to_port,
            "sources" => sources }
        end
      end
    end
  end
end
