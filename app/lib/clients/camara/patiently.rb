module Camara
  # Blocking wrapper for code that is NOT serving a web request or running in a
  # worker (rake tasks, console, scripts): sleeps through Camara::Throttled
  # instead of re-scheduling. Never use it in a controller, view or job.
  # Camara::CircuitOpen is deliberately not waited out (the cooldown can last many
  # minutes): the task fails with it, and is safe to rerun later (imports are idempotent).
  module Patiently
    MAX_WAITS = 60

    def self.call
      waits = 0
      begin
        yield
      rescue Throttled => e
        raise if (waits += 1) > MAX_WAITS

        sleep(e.retry_after + 0.05)
        retry
      end
    end
  end
end
