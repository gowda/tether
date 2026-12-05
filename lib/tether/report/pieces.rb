# frozen_string_literal: true

module Tether
  class Report
    # Small pieces that cards and details pages share.
    module Pieces
      def sampled_clusters
        @sampled_clusters ||= @store.inventory.filter_map do |row|
          row["arn"] if row["resource_type"] == "ecs:cluster" && row.dig("details", "tasks_listed") == true
        end
      end

      def topologies(repository)
        rows = @store.state_rows(include_data: true).select { |row| row["repository"] == repository }
        rows.group_by { |row| row["environment"] }.sort.map do |environment, list|
          topology = Topology.new(
            list, owners: resource_owners, tasks: running_tasks, sampled_clusters: sampled_clusters
          )
          [environment, topology]
        end
      end

      def node_id(node)
        "r-#{Digest::SHA1.hexdigest(node.key)[0, 12]}"
      end

      private

      def ownership_badge(node)
        return "" if node.managed?

        where = node.placeholder ? "not in this state" : "read, not managed here"
        owner = node.owner ? "managed by #{node.owner}" : where
        %(<span class="badge ext" title="#{h(where)}">#{h(owner)}</span>)
      end

      def short_commit(row, key)
        commit = row[key]
        word = key == "created" ? "created" : "changed"
        return "#{word}: commit not found" unless commit

        sha = commit["sha"][0, 8]
        repo = github(row["repository"])
        link = repo ? %(<a href="https://github.com/#{h(repo)}/commit/#{h(commit['sha'])}">#{sha}</a>) : sha
        %(<span title="#{h(commit['subject'])}">#{word} #{h(commit['authored_at'][0, 10])} #{link}</span>)
      end

      def running_tasks
        @running_tasks ||= @store.inventory.select { |resource| resource["resource_type"] == "ecs:task" }
      end

      # Which repository manages a resource that this one only reads, from
      # the managed_by tag in discovery.
      def resource_owners
        @resource_owners ||= @store.inventory.each_with_object({}) do |resource, owners|
          owner = resource["tags"]["managed_by"]
          next unless owner

          owners[resource["arn"]] = owner
          owners[resource["arn"].split(%r{[:/]}).last] = owner
        end
      end

      def chip_groups(topology, edges)
        edges.group_by(&:label).map do |label, list|
          chips = list.map do |edge|
            %(<a class="chip" href="##{node_id(edge.node)}" title="#{h(topology.name(edge.node))}">) +
              %(#{h(topology.short_name(edge.node))}</a>)
          end
          next %(<div class="chips"><span class="edge">#{h(label)}</span>#{chips.join}</div>) if chips.size <= 4

          %(<details class="chips"><summary><span class="edge">#{h(label)}</span> #{chips.size}</summary>) +
            %(<div class="chips">#{chips.join}</div></details>)
        end.join
      end

      def ref_links(topology, edges)
        edges.map do |edge|
          %(<div class="refs"><span class="edge">#{h(edge.label)}</span>) +
            %(<a class="ref" href="#card-#{node_id(edge.node)}">→ #{h(topology.short_name(edge.node))} ) +
            %(<span class="kind">#{h(topology.kind(edge.node))}</span></a></div>)
        end.join
      end
    end
  end
end
