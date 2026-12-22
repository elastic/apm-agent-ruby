# frozen_string_literal: true

require_relative 'queue_time_middleware'

ElasticAPM.start(service_name: 'queue-time-example')
at_exit { ElasticAPM.stop }

use ElasticAPM::Middleware
use QueueTimeMiddleware

run lambda { |env|
  sleep 2 if env['PATH_INFO'] == '/slow'
  [200, { 'content-type' => 'text/plain' }, ["Hello from Puma!\n"]]
}
