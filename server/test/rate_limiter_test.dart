import 'package:lore_server/lore_server.dart';
import 'package:test/test.dart';

/// The token-bucket behind every published rate-limit number:
/// /docs, /llms.txt, mcp.json and the OpenAPI spec all state the SAME
/// values — reads 20/s per IP with burst 40, agent writes 1/s with burst 5
/// (the write-side numbers are constructed in app.dart and pinned
/// behaviorally by routes_test.dart / mcp_handler_test.dart). These unit
/// tests pin the default constructor values and the bucket arithmetic the
/// docs' numbers describe, with an injected clock (never sleeps).
void main() {
  group('published defaults', () {
    test('the MCP read limiter default IS the published 20/s burst-40', () {
      // app.dart wires `limiter: RateLimiter()` (defaults) for the MCP
      // IP limiter — if these defaults drift, the docs lie.
      final limiter = RateLimiter();
      expect(limiter.ratePerSecond, 20);
      expect(limiter.burstCapacity, 40);
    });
  });

  group('bucket arithmetic', () {
    test('burst capacity, then refusal, then sustained refill', () {
      var nowMs = 0;
      final limiter =
          RateLimiter(ratePerSecond: 2, burstCapacity: 3, clock: () => nowMs);
      // Burst: 3 instant allows, the 4th is refused.
      expect(limiter.allow('ip'), isTrue);
      expect(limiter.allow('ip'), isTrue);
      expect(limiter.allow('ip'), isTrue);
      expect(limiter.allow('ip'), isFalse);
      // Half a second refills exactly one token at 2/s …
      nowMs += 500;
      expect(limiter.allow('ip'), isTrue);
      expect(limiter.allow('ip'), isFalse);
      // … and a full second refills two (capped at burst capacity).
      nowMs += 1000;
      expect(limiter.allow('ip'), isTrue);
      expect(limiter.allow('ip'), isTrue);
      expect(limiter.allow('ip'), isFalse);
    });

    test('refill never exceeds the burst capacity', () {
      var nowMs = 0;
      final limiter =
          RateLimiter(ratePerSecond: 100, burstCapacity: 5, clock: () => nowMs);
      nowMs += 60 * 1000; // a minute idle would refund 6000 tokens
      for (var i = 0; i < 5; i++) {
        expect(limiter.allow('ip'), isTrue, reason: 'allow $i');
      }
      expect(limiter.allow('ip'), isFalse);
    });

    test('keys are independent (per-IP reads, per-agent writes)', () {
      var nowMs = 0;
      final limiter =
          RateLimiter(ratePerSecond: 1, burstCapacity: 2, clock: () => nowMs);
      expect(limiter.allow('agent-a'), isTrue);
      expect(limiter.allow('agent-a'), isTrue);
      expect(limiter.allow('agent-a'), isFalse);
      // A different key gets its own full bucket.
      expect(limiter.allow('agent-b'), isTrue);
      expect(limiter.allow('agent-b'), isTrue);
      expect(limiter.allow('agent-b'), isFalse);
    });
  });
}
