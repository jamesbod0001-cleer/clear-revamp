import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';

/// A screen whose code is a separate file on the web, fetched the first time the screen is opened.
/// This keeps the main script under the host's 10 MB compression limit (see scripts/deploy-testing.sh).
/// On phones the code is already in the app and [load] finishes at once.
class DeferredScreen extends StatefulWidget {
  const DeferredScreen({super.key, required this.load, required this.builder});

  /// The deferred import's `loadLibrary`.
  final Future<void> Function() load;

  /// Builds the screen once its code is here.
  final Widget Function() builder;

  @override
  State<DeferredScreen> createState() => _DeferredScreenState();
}

class _DeferredScreenState extends State<DeferredScreen> {
  late Future<void> _loading = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
        future: _loading,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.done && !snap.hasError) return widget.builder();
          return Scaffold(
            body: Center(
              child: snap.hasError
                  // The file could not be fetched (offline, or a new version went out): one tap tries again.
                  ? IconButton(
                      icon: const Icon(Icons.refresh),
                      tooltip: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
                      onPressed: () => setState(() => _loading = widget.load()),
                    )
                  : const CircularProgressIndicator(color: AppColors.secondary),
            ),
          );
        },
      );
}
