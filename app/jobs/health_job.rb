# frozen_string_literal: true

# Reads health hints for an account: alarms in ALARM, ECS services running
# fewer tasks than they want, and dead-letter queues with messages.
class HealthJob < TrackedJob
  def perform(account, session: AwsSession.new(account))
    track do |run|
      signals = alarms(account, session) + short_services(account) + dead_letters(account, session)
      commit_source do
        HealthSignal.transaction do
          HealthSignal.where(project: account.project, account: account.slug).delete_all
          signals.each { |signal| HealthSignal.create!(project: account.project, account: account.slug, **signal) }
        end
      end
      run.say("#{signals.size} health hints")
    end
  end

  private

  def run_target(account, *)
    [account.project, "health", account.slug]
  end

  def alarms(_account, session)
    session.cloudwatch.describe_alarms(state_value: "ALARM").flat_map(&:metric_alarms).map do |alarm|
      { arn: alarm.alarm_arn, kind: "alarm", severity: "critical",
        message: "#{alarm.alarm_name} is in ALARM", data: { reason: alarm.state_reason } }
    end
  end

  # Compares each service's desired count from Terraform state with the
  # tasks discovery found running.
  def short_services(account)
    running = ProjectContext.new(account.project).tasks.group_by { |task| task.dig("details", "group") }
    services = StateResource.managed.where(project: account.project, account: account.slug, tf_type: "aws_ecs_service")
    services.filter_map do |service|
      name = service.tf_attributes["name"]
      desired = service.tf_attributes["desired_count"].to_i
      count = running.fetch("service:#{name}", []).size
      next if desired.zero? || count >= desired || service.arn.blank?

      { arn: service.arn, kind: "tasks", severity: "warning",
        message: "#{name} is running #{count} of #{desired} tasks", data: { desired: desired, running: count } }
    end
  end

  def dead_letters(account, session)
    queues = InventoryItem.where(project: account.project, account: account.slug, resource_type: "sqs:queue")
                          .select { |item| item.arn.match?(/dlq|dead/i) }
    queues.filter_map do |item|
      _, _, _, region, id, name = item.arn.split(":", 6)
      url = "https://sqs.#{region}.amazonaws.com/#{id}/#{name}"
      waiting = session.sqs.get_queue_attributes(queue_url: url, attribute_names: ["ApproximateNumberOfMessages"])
                       .attributes["ApproximateNumberOfMessages"].to_i
      next if waiting.zero?

      { arn: item.arn, kind: "dead_letters", severity: "warning",
        message: "#{name} has #{waiting} messages waiting", data: { waiting: waiting } }
    rescue Aws::SQS::Errors::ServiceError
      nil
    end
  end
end
