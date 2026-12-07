import 'package:cleer/ui/storefront/widgets/listing_photo_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  testWidgets('each photo on a listing can be taken off before saving', (tester) async {
    late List<String> kept;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: HookBuilder(builder: (context) {
              final photos = useState(['https://example.test/a.jpg', 'https://example.test/b.jpg', 'https://example.test/c.jpg']);
              kept = photos.value;
              return ListingPhotoStrip(keys: photos.value, onRemove: (k) => photos.value = [...photos.value]..remove(k));
            }),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('Remove photo'), findsNWidgets(3));
    await tester.tap(find.byTooltip('Remove photo').at(1));
    await tester.pump();
    expect(kept, ['https://example.test/a.jpg', 'https://example.test/c.jpg']);
    expect(find.byTooltip('Remove photo'), findsNWidgets(2));
  });
}
