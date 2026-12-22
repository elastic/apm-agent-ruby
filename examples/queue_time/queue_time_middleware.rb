# frozen_string_literal: true

require 'elastic-apm'
require 'logger'
require 'puma'
require 'puma/server'

# rubocop:disable Style/Documentation
module PumaQueueTime
  STARTED = 'elastic_apm.puma.queue_started_us'
  DURATION = 'elastic_apm.puma.queue_duration_us'

  def self.now
    Process.clock_gettime(Process::CLOCK_MONOTONIC, :microsecond)
  end

  module ThreadPool
    def <<(work)
      work.env[STARTED] = PumaQueueTime.now if work.is_a?(Puma::Client) && work.env
      super
    end
  end

  module Server
    def process_client(processor, client)
      if (started = client.env.delete(STARTED))
        client.env[DURATION] = client.env.fetch(DURATION, 0) + PumaQueueTime.now - started
      end
      super
    end
  end
end

Puma::ThreadPool.prepend(PumaQueueTime::ThreadPool)
Puma::Server.prepend(PumaQueueTime::Server)

# rubocop:enable Style/Documentation

# Adds a Puma thread-pool queue span to the current transaction.
class QueueTimeMiddleware # rubocop:disable Style/OneClassPerFile
  def initialize(app, logger: Logger.new($stderr))
    @app = app
    @logger = logger
  end

  def call(env)
    queue_us = env[PumaQueueTime::DURATION]
    record_queue_span(queue_us) if queue_us
    @app.call(env)
  end

  private

  def record_queue_span(queue_us)
    unless queue_us.is_a?(Numeric) && queue_us.finite? && queue_us >= 0
      @logger.warn('Puma queue span omitted: invalid queue duration')
      return
    end

    transaction = ElasticAPM.current_transaction
    return unless transaction && queue_us > 0

    span = ElasticAPM.agent.start_span(
      'Puma queue time', 'custom',
      subtype: 'queue',
      parent: transaction
    )
    return unless span

    timestamp = transaction.timestamp - queue_us
    clock_start = transaction.instance_variable_get(:@clock_start) - queue_us

    transaction.instance_variable_set(:@timestamp, timestamp)
    transaction.instance_variable_set(:@clock_start, clock_start)
    span.instance_variable_set(:@timestamp, timestamp)
    span.instance_variable_set(:@clock_start, clock_start)

    ElasticAPM.end_span(span)
  end
end
