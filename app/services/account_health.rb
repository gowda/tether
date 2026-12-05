# frozen_string_literal: true

class AccountHealth
  def initialize(account, session)
    @account = account
    @session = session
    @inventory = InventoryItem.where(project: account.project, account: account.slug)
  end

  def signals
    regions.flat_map { |region| alarms(region) } + service_signals + queue_signals + discovery_status
  end

  private

  def regions
    (@inventory.distinct.pluck(:region) + [@account.region]).compact.uniq.grep(/\A[a-z]{2}(?:-[a-z0-9]+)+-\d+\z/)
  end

  def alarms(region)
    @session.cloudwatch(region).describe_alarms(
      state_value: "ALARM", alarm_types: %w[MetricAlarm CompositeAlarm]
    ).each_page.flat_map do |page|
      (page.metric_alarms + page.composite_alarms).map do |alarm|
        { arn: alarm.alarm_arn, kind: "alarm", severity: "critical",
          message: "#{alarm.alarm_name} is in ALARM", data: { reason: alarm.state_reason } }
      end
    end
  rescue Aws::Errors::ServiceError, AwsSession::UnverifiedAccount
    [unavailable("health:#{@account.slug}:alarms:#{region}", "Alarm status is unavailable in #{region}.")]
  end

  def service_signals
    @inventory.where(resource_type: "ecs:service").filter_map do |service|
      desired, running = service.details.values_at("desired", "running")
      name = service.arn.split("/").last
      unless desired.is_a?(Integer) && running.is_a?(Integer)
        next unavailable(service.arn, "Task counts for #{name} are unavailable.")
      end
      next unless running < desired

      { arn: service.arn, kind: "tasks", severity: "warning",
        message: "#{name} is running #{running} of #{desired} tasks", data: { desired: desired, running: running } }
    end
  end

  def queue_signals
    queues = @inventory.where(resource_type: "sqs:queue").to_a
    targets = queues.filter_map { |queue| queue.details["dead_letter_queue"] }.to_set
    queues.filter_map do |queue|
      queue_signal(queue) if targets.include?(queue.arn) || queue.arn.split(":").last.match?(/dlq|dead/i)
    end
  end

  def queue_signal(queue)
    _, partition, _, region, id, name = queue.arn.split(":", 6)
    domain = partition == "aws-cn" ? "amazonaws.com.cn" : "amazonaws.com"
    url = "https://sqs.#{region}.#{domain}/#{id}/#{name}"
    attributes = @session.sqs(region).get_queue_attributes(
      queue_url: url, attribute_names: ["ApproximateNumberOfMessages"]
    ).attributes
    waiting = Integer(attributes["ApproximateNumberOfMessages"], exception: false)
    return unavailable(queue.arn, "Message count for #{name} is unavailable.") unless waiting
    return if waiting.zero?

    { arn: queue.arn, kind: "dead_letters", severity: "warning",
      message: "#{name} has #{waiting} messages waiting", data: { waiting: waiting } }
  rescue Aws::Errors::ServiceError, AwsSession::UnverifiedAccount
    unavailable(queue.arn, "Message count for #{name} is unavailable.")
  end

  def discovery_status
    return [] if @account.project.setting("discovery:#{@account.account_id}")

    [unavailable("health:#{@account.slug}:discovery", "Discovery has not sampled #{@account.name} yet.")]
  end

  def unavailable(arn, message)
    { arn: arn, kind: "unavailable", severity: "warning", message: message, data: {} }
  end
end
