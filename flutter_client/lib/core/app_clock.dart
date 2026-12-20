// QA-011: єдине джерело поточного часу в застосунку — `clock.now()`.
// Код у lib/ імпортує цей файл, а не package:clock і не DateTime.now(),
// щоб тести могли перевірити будь-яку дату (test/flutter_test_config.dart, TEST_NOW).
import 'package:clock/clock.dart' as base;
import 'package:flutter/foundation.dart';

export 'package:clock/clock.dart' show Clock, withClock;

/// Зсув часу лише для тестів: увесь набір «переїжджає» в іншу дату, а годинник
/// далі йде (і в віджет-тестах — разом із `pump`).
@visibleForTesting
Duration debugTimeShift = Duration.zero;

/// Поточний годинник: package:clock (працює з `withClock` і fake-async) + [debugTimeShift].
base.Clock get clock =>
    debugTimeShift == Duration.zero ? base.clock : base.Clock(() => base.clock.now().add(debugTimeShift));
