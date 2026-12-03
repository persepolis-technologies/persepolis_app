import Nat "mo:core/Nat";
import Queue "mo:core/Queue";
import Runtime "mo:core/Runtime";
import { test } "mo:test";
import Limits "../src/limits";
import Samples "../src/lib/Samples";
import Types "../src/types";

let second : Nat = Limits.minuteNs / 60;

func assertPoints(
  samples : Queue.Queue<Types.HashratePoint>,
  expectedSeconds : [Nat],
  expectedHashrates : [Nat],
) {
  let actual = samples.toArray();
  if (actual.size() != expectedHashrates.size() or expectedSeconds.size() != expectedHashrates.size()) {
    Runtime.trap(
      "expected " # debug_show (expectedHashrates.size()) # " points, got " # debug_show (actual.size())
    );
  };
  var i : Nat = 0;
  while (i < actual.size()) {
    let point = actual[i];
    let expected : Types.HashratePoint = {
      at = (expectedSeconds[i] * second).toInt();
      hashrateHs = expectedHashrates[i];
    };
    if (point != expected) {
      Runtime.trap("point " # debug_show (i) # " was " # debug_show (point) # ", expected " # debug_show (expected));
    };
    i += 1;
  };
};

func recordEvery(stepSeconds : Nat, count : Nat) : Queue.Queue<Types.HashratePoint> {
  let samples = Queue.empty<Types.HashratePoint>();
  var i : Nat = 0;
  while (i < count) {
    Samples.recordSample(samples, (stepSeconds * i * second).toInt(), i + 1);
    i += 1;
  };
  samples;
};

test("45s pushes keep one point per minute", func() {
  // 20 pushes from t=0. The old gap rule left a single point.
  let samples = recordEvery(45, 20);
  assertPoints(
    samples,
    [45, 90, 135, 225, 270, 315, 405, 450, 495, 585, 630, 675, 765, 810, 855],
    [2, 3, 4, 6, 7, 8, 10, 11, 12, 14, 15, 16, 18, 19, 20],
  );
});

test("59s pushes keep one point per minute", func() {
  let samples = recordEvery(59, 20);
  assertPoints(
    samples,
    [59, 118, 177, 236, 295, 354, 413, 472, 531, 590, 649, 708, 767, 826, 885, 944, 1003, 1062, 1121],
    [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
  );
});

test("alternating 55s and 62s pushes keep one point per minute", func() {
  // 20 pushes. The old gap rule kept 10 of them.
  let samples = Queue.empty<Types.HashratePoint>();
  var atSeconds : Nat = 0;
  var i : Nat = 0;
  while (i < 20) {
    if (i > 0) {
      atSeconds += if (i % 2 == 1) { 55 } else { 62 };
    };
    i += 1;
    Samples.recordSample(samples, (atSeconds * second).toInt(), i);
  };
  assertPoints(
    samples,
    [55, 117, 172, 234, 289, 351, 406, 468, 523, 585, 640, 702, 757, 819, 874, 936, 991, 1053, 1108],
    [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
  );
});

test("a later push in the same minute replaces that point", func() {
  let samples = Queue.empty<Types.HashratePoint>();
  Samples.recordSample(samples, (10 * second).toInt(), 1);
  Samples.recordSample(samples, (50 * second).toInt(), 2);
  assertPoints(samples, [50], [2]);
});

test("a push one nanosecond before the next minute stays in the bucket", func() {
  let minute = Limits.minuteNs.toInt();
  let samples = Queue.empty<Types.HashratePoint>();
  Samples.recordSample(samples, 0, 1);
  Samples.recordSample(samples, minute - 1, 2);
  let only = samples.peekBack() ?? Runtime.trap("missing point");
  assert samples.size() == 1;
  assert only.at == minute - 1;
  assert only.hashrateHs == 2;
});

test("a push exactly on the next minute is a new point", func() {
  let minute = Limits.minuteNs.toInt();
  let samples = Queue.empty<Types.HashratePoint>();
  Samples.recordSample(samples, 0, 1);
  Samples.recordSample(samples, minute, 2);
  assert samples.size() == 2;
  let first = samples.peekFront() ?? Runtime.trap("missing point");
  let last = samples.peekBack() ?? Runtime.trap("missing point");
  assert first.at == 0 and first.hashrateHs == 1;
  assert last.at == minute and last.hashrateHs == 2;
});

test("a short gap that crosses the minute still appends", func() {
  // 45s then 70s is a 25s gap, and the old rule deleted the first point.
  let samples = Queue.empty<Types.HashratePoint>();
  Samples.recordSample(samples, (45 * second).toInt(), 1);
  Samples.recordSample(samples, (70 * second).toInt(), 2);
  assertPoints(samples, [45, 70], [1, 2]);
});

test("exactly 43200 points inside the window are kept", func() {
  let minute = Limits.minuteNs.toInt();
  let samples = Queue.empty<Types.HashratePoint>();
  var i : Nat = 0;
  while (i < Limits.maxSamples) {
    samples.pushBack({ at = i.toInt() * minute; hashrateHs = i });
    i += 1;
  };
  Samples.trimSamples(samples, (Limits.maxSamples - 1).toInt() * minute);
  assert samples.size() == Limits.maxSamples;
  let oldest = samples.peekFront() ?? Runtime.trap("missing point");
  assert oldest.at == 0 and oldest.hashrateHs == 0;
});

test("the 43201st minute drops the oldest point even though it is still inside 30 days", func() {
  let minute = Limits.minuteNs.toInt();
  let samples = Queue.empty<Types.HashratePoint>();
  var i : Nat = 0;
  while (i < Limits.maxSamples) {
    samples.pushBack({ at = i.toInt() * minute; hashrateHs = i });
    i += 1;
  };
  // Oldest age is exactly 30 days, which retention still allows.
  Samples.recordSample(samples, Limits.maxSamples.toInt() * minute, 9);
  assert samples.size() == Limits.maxSamples;
  let oldest = samples.peekFront() ?? Runtime.trap("missing point");
  let newest = samples.peekBack() ?? Runtime.trap("missing point");
  assert oldest.at == minute and oldest.hashrateHs == 1;
  assert newest.at == Limits.retentionNs.toInt() and newest.hashrateHs == 9;
});

test("a point aged exactly 30 days stays", func() {
  let samples = Queue.empty<Types.HashratePoint>();
  Samples.recordSample(samples, 0, 1);
  Samples.recordSample(samples, Limits.retentionNs.toInt(), 2);
  assert samples.size() == 2;
  let oldest = samples.peekFront() ?? Runtime.trap("missing point");
  let newest = samples.peekBack() ?? Runtime.trap("missing point");
  assert oldest.at == 0 and oldest.hashrateHs == 1;
  assert newest.at == Limits.retentionNs.toInt() and newest.hashrateHs == 2;
});

test("a point one nanosecond past 30 days is dropped", func() {
  let retention = Limits.retentionNs.toInt();
  let samples = Queue.empty<Types.HashratePoint>();
  Samples.recordSample(samples, 0, 1);
  Samples.recordSample(samples, retention, 2);
  // Same minute as the 30-day point, so that point is replaced, and the
  // original is now one nanosecond past retention.
  Samples.recordSample(samples, retention + 1, 3);
  assert samples.size() == 1;
  let only = samples.peekBack() ?? Runtime.trap("missing point");
  assert only.at == retention + 1 and only.hashrateHs == 3;
});

test("retention drops every expired point and keeps one aged exactly 30 days", func() {
  let minute = Limits.minuteNs.toInt();
  let retention = Limits.retentionNs.toInt();
  let samples = Queue.empty<Types.HashratePoint>();
  Samples.recordSample(samples, 0, 1);
  Samples.recordSample(samples, minute, 2);
  Samples.recordSample(samples, retention + minute, 3);
  assert samples.size() == 2;
  let oldest = samples.peekFront() ?? Runtime.trap("missing point");
  let newest = samples.peekBack() ?? Runtime.trap("missing point");
  assert oldest.at == minute and oldest.hashrateHs == 2;
  assert newest.at == retention + minute and newest.hashrateHs == 3;
});
