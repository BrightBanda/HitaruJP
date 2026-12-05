import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Keeps one failing widget or stray async error from taking the app down or
/// leaving a grey box on screen.
///
/// - Framework errors are logged (and still shown red in debug builds).
/// - Errors no one awaited are logged instead of reaching the zone root.
/// - In release, a widget that throws while building is replaced by a small,
///   calm notice rather than Flutter's grey error box.
abstract final class CrashGuard {
  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if (_isNoise(details.exception)) return;
      (previous ?? FlutterError.presentError)(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      debugPrint('Uncaught error: $error\n$stack');
      return true; // handled: logged, and the app carries on
    };
    if (kReleaseMode) {
      ErrorWidget.builder = (_) => const _BrokenWidgetNotice();
    }
  }

  /// Image loads that fail offline are reported as framework errors but are
  /// already shown as placeholders; logging every one hides real problems.
  static bool _isNoise(Object error) => error is NetworkImageLoadException;
}

class _BrokenWidgetNotice extends StatelessWidget {
  const _BrokenWidgetNotice();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(12),
    child: Center(
      child: Text(
        'Something went wrong here. Go back and try again.',
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        style: TextStyle(color: Color(0xFF8A8F98), fontSize: 13),
      ),
    ),
  );
}

/// Shown when the app could not start at all (for example, Firebase failed
/// to initialise), with a button that tries again.
class StartupFailedApp extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const StartupFailedApp({
    super.key,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 48),
                const SizedBox(height: 16),
                const Text(
                  'HitaruJP could not start',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Check your connection and try again.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: onRetry,
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
