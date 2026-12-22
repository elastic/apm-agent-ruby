# Puma queue-time span example

This example records a `Puma queue time` span by hooking into Puma's thread pool
from the application; it does not modify the Puma or Elastic APM gems.

**Experimental:** This uses private Puma and agent internals and is demonstrated
with Puma 8.2.0 only. Upgrades can break it. Backdating the transaction increases
its reported duration and may distort breakdown metrics.

## Run

From this directory, with an APM server on localhost:

```sh
bundle install
export ELASTIC_APM_SERVER_URL=http://127.0.0.1:8200
export ELASTIC_APM_API_REQUEST_TIME=5s
export ELASTIC_APM_TRANSACTION_SAMPLE_RATE=1
bundle exec puma -t 1:1 -b tcp://127.0.0.1:9292 config.ru
```

Configure `ELASTIC_APM_SECRET_TOKEN` or `ELASTIC_APM_API_KEY` if your intake
requires authentication. Use an unused port if necessary.

In another terminal, occupy the only Puma thread for two seconds and send
another request:

```sh
curl -s http://127.0.0.1:9292/slow &
sleep 0.25
curl http://127.0.0.1:9292/
```

In Elastic APM, open the second sampled transaction for `queue-time-example`.
Its trace should contain a `Puma queue time` span. If both requests finish too
quickly to observe queueing, repeat the commands.

## What it measures

The hooks measure elapsed monotonic time from just before Puma enqueues a
connection in its thread-pool backlog until a worker begins processing it. If
Puma puts the same request back into the thread pool after buffering, those
waits are added together. The example places their total immediately before the Rack
transaction as a **synthetic** span; separate waits may have occurred at
different times.

Puma queues connections, which may not yet contain a complete request; queue
time can therefore overlap with data arriving. It excludes the kernel's socket
backlog and time spent buffering outside the thread-pool backlog. With
keep-alive connections, Puma can process another request on an already occupied
worker without queueing it; that request has no queue-time span. Unsampled
requests and requests where the agent cannot create a span are not backdated.

For another Rack application, load `queue_time_middleware.rb` before starting
Puma and place `QueueTimeMiddleware` immediately inside
`ElasticAPM::Middleware`. Do not add a second Elastic APM middleware if your
framework already installs it. The hooks apply to Puma servers in that process.
