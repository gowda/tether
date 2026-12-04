# frozen_string_literal: true

# Collects and stores discovery for one AWS account.
class DiscoveryCollection
  def run(account, session, run, commit:)
    discovery = discover(account, session, run)
    annotate(discovery.resources, session, run)
    commit.call do
      store = IndexStore.new(account.project)
      store.replace_inventory(account.slug, discovery.resources.map { |r| r.transform_keys(&:to_sym) })
      store.set_meta("discovery:#{account.account_id}", discovery.collected_at)
    end
    run.say("Stored #{discovery.resources.size} resources")
  end

  private

  def annotate(resources, session, run)
    progress = ->(line) { run.say(line) }
    Tether::Collectors::LoadBalancerChains.new(elb: ->(region) { session.elb(region) },
                                               ecs: ->(region) { session.ecs(region) },
                                               progress: progress).annotate(resources)
    Tether::Collectors::ResourceFacts.new(clients: ->(service, region) { session.for_service(service, region) },
                                          progress: progress).annotate(resources)
  end

  def discover(account, session, run)
    tasks = Tether::Collectors::EcsTasks.new(clients: ->(region) { session.ecs(region) })
    Tether::Collectors::Discover.new(client: session.resource_explorer, sts: session.sts,
                                     account_id: account.account_id, progress: ->(line) { run.say(line) },
                                     ecs_tasks: tasks)
                                .collect(view_arn: account.resource_explorer_view_arn.presence)
  end
end
