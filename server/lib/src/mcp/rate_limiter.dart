/// In-process token-bucket rate limiter (owner policy 2026-12-13: the MCP
/// surface is limited to 20 requests/second).
///
/// Buckets are keyed by an arbitrary string (the MCP handler uses the
/// client IP). Limits are PER SERVER INSTANCE: Cloud Run scales instances
/// horizontally, so the effective global ceiling is
/// `rate * instance_count` — acceptable for v1 abuse control; a shared
/// limiter is on the post-launch list with the auth/monetization work.
///
/// The clock is injectable (milliseconds since epoch) so tests never sleep.
class RateLimiter {
  RateLimiter({
    this.ratePerSecond = 20,
    this.burstCapacity = 40,
    final int Function()? clock,
  }) : _now = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// Sustained refill rate (tokens per second).
  final int ratePerSecond;

  /// Maximum instant burst on top of the sustained rate.
  final int burstCapacity;

  /// Idle buckets older than this are dropped on the next housekeeping pass.
  static const int _idleEvictMs = 10 * 60 * 1000;
  static const int _evictScanThreshold = 1024;

  final int Function() _now;
  final Map<String, _Bucket> _buckets = <String, _Bucket>{};

  /// Consumes one token for [key]; false when over budget (caller answers
  /// 429). Tokens refill continuously at [ratePerSecond] up to
  /// [burstCapacity].
  bool allow(final String key) {
    final nowMs = _now();
    _evictIdle(nowMs);
    final bucket = _buckets.putIfAbsent(key,
        () => _Bucket(tokens: burstCapacity.toDouble(), lastRefillMs: nowMs));
    // Refill: fractional tokens accumulate across calls.
    final elapsedMs = nowMs - bucket.lastRefillMs;
    if (elapsedMs > 0) {
      bucket.tokens = <double>[
        burstCapacity.toDouble(),
        bucket.tokens + elapsedMs * ratePerSecond / 1000.0,
      ].reduce((final a, final b) => a < b ? a : b);
      bucket.lastRefillMs = nowMs;
    }
    if (bucket.tokens < 1) return false;
    bucket.tokens -= 1;
    return true;
  }

  void _evictIdle(final int nowMs) {
    if (_buckets.length < _evictScanThreshold) return;
    _buckets.removeWhere(
        (final _, final bucket) => nowMs - bucket.lastRefillMs > _idleEvictMs);
  }
}

class _Bucket {
  _Bucket({required this.tokens, required this.lastRefillMs});

  double tokens;
  int lastRefillMs;
}
