# frozen_string_literal: true

module Tether
  class Report
    # The running tasks of an ECS service, as discovery last saw them.
    module Tasks
      def tasks_html(topology, service)
        return "" unless service.type == "aws_ecs_service" && topology.tasks_loaded?(service)

        tasks = topology.tasks(service).sort_by { |task| task["details"]["started_at"].to_s }
        label = %(<div class="edge">running tasks · #{tasks.size}#{desired_warning(service, tasks)}</div>)
        return %(#{label}<p class="note">None when discovery ran.</p>) if tasks.empty?

        cards = tasks.map { |task| task_card(topology, service, task) }
        %(#{label}<div class="row tasks">#{cards.join}</div>)
      end

      private

      def desired_warning(service, tasks)
        desired = service.attributes["desired_count"]
        return "" if desired.nil? || tasks.size == desired.to_i

        %( <span class="warn">of #{desired} desired</span>)
      end

      def task_card(topology, service, task)
        d = task["details"]
        icon = Icons.for_type("aws_ecs_task_definition")
        status = [d["last_status"], d["health_status"]].compact.reject { |s| s == "UNKNOWN" }.map(&:downcase)
        %(<article class="card task" title="#{h(task['arn'])}"><header><span class="#{icon}" aria-hidden="true">) +
          %(</span><span class="title"><strong>#{h(task['arn'].split('/').last[0, 8])}</strong>) +
          %(<span class="kind">ECS task · #{h(status.join(', '))}</span></span></header>) +
          %(<div class="facts">#{task_facts(topology, service, d).map do |fact|
            "<div>#{fact}</div>"
          end.join}</div></article>)
      end

      def task_facts(topology, service, details)
        facts = [revision_fact(topology, service, details)]
        facts << "started #{h(details['started_at'].to_s.tr('T', ' ')[0, 16])} UTC" if details["started_at"]
        facts << h([details["availability_zone"], details["private_ip"]].compact.join(" · "))
        facts.reject(&:empty?)
      end

      # A task on an older revision than its service asks for is mid-deploy
      # or stuck; say so.
      def revision_fact(topology, service, details)
        revision = topology.strip_affixes(details["task_definition_arn"].to_s.split("/").last.to_s)
        current = topology.strip_affixes(service.attributes["task_definition"].to_s.split("/").last.to_s)
        return h(revision) if current.empty? || revision == current

        %(<span class="warn">runs #{h(revision)}, service wants #{h(current)}</span>)
      end
    end
  end
end
