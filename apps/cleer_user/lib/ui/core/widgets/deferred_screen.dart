import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'reload_page_stub.dart' if (dart.library.js_interop) 'reload_page_web.dart';

/// A screen whose code is a separate file on the web, fetched the first time the screen is opened.
/// This keeps the main script under the host's 10 MB compression limit (see scripts/deploy-testing.sh).
/// On phones the code is already in the app and [load] finishes at once.
class DeferredScreen extends StatefulWidget {
  const DeferredScreen({super.key, required this.load, required this.builder, this.reload = reloadPage});

  /// The deferred import's `loadLibrary`.
  final Future<void> Function() load;

  /// Builds the screen once its code is here.
  final Widget Function() builder;

  /// Reloads the page (web). Used when trying again has already failed once: after a new version goes out, a tab
  /// opened before it asks for files the new version no longer has, and only a reload fetches the new ones.
  final void Function() reload;

  @override
  State<DeferredScreen> createState() => _DeferredScreenState();
}

class _DeferredScreenState extends State<DeferredScreen> {
  late Future<void> _loading = _load();
  int _retries = 0;

  /// The fetch, with its failure marked as handled: the FutureBuilder below shows it, so it isn't also reported as
  /// an uncaught error.
  Future<void> _load() => widget.load()..ignore();

  void _tryAgain() {
    if (_retries++ >= 1) return widget.reload();
    setState(() {
      _loading = _load();
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _loading,
    builder: (context, snap) {
      if (snap.connectionState == ConnectionState.done && !snap.hasError) return widget.builder();
      return Scaffold(
        body: Center(
          child: snap.hasError
              // The file could not be fetched (offline, or a new version went out): the first tap tries again, the next
              // reloads the page.
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tr.pageDidNotLoad,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 15, height: 1.4),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(tr.tryAgain),
                        onPressed: _tryAgain,
                      ),
                    ],
                  ),
                )
              : const CircularProgressIndicator(color: AppColors.secondary),
        ),
      );
    },
  );
}
