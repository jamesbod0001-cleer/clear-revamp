import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/live_delivery_map.dart' show mapAttributions;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

/// Lagos Island, where the map opens when nothing better is known.
const _lagos = LatLng(6.4550, 3.3941);

/// Opens a map; the buyer taps the meeting point and confirms. Returns null when they back out.
/// Same tiles as the delivery map, so it works in a browser as well as on a phone.
Future<LatLng?> showMeetupPinMap(BuildContext context, {LatLng? start}) =>
    showDialog<LatLng>(context: context, builder: (_) => _MeetupPinMap(start: start));

class _MeetupPinMap extends HookWidget {
  const _MeetupPinMap({this.start});
  final LatLng? start;
  @override
  Widget build(BuildContext context) {
    final pin = useState<LatLng?>(start);
    const tileUrl = String.fromEnvironment('MAP_TILE_URL', defaultValue: 'https://tiles.stadiamaps.com/tiles/alidade_smooth/{z}/{x}/{y}{r}.png');
    const attribution = String.fromEnvironment('MAP_ATTRIBUTION', defaultValue: '© Stadia Maps © OpenMapTiles © OpenStreetMap');
    return AlertDialog(
      title: Text(tr.meetupPinTitle),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      content: SizedBox(width: 420, height: 360, child: ClipRRect(borderRadius: BorderRadius.circular(10), child: FlutterMap(
        key: const ValueKey('meetupPinMap'),
        options: MapOptions(initialCenter: start ?? _lagos, initialZoom: start == null ? 11 : 16, onTap: (_, p) => pin.value = p),
        children: [
          TileLayer(urlTemplate: tileUrl, userAgentPackageName: 'com.cleerpayments.cleer', retinaMode: tileUrl.contains('{r}') && RetinaMode.isHighDensity(context)),
          if (pin.value != null) MarkerLayer(markers: [Marker(point: pin.value!, width: 44, height: 44, alignment: Alignment.topCenter, child: const Icon(Icons.location_pin, size: 40, color: Colors.red))]),
          RichAttributionWidget(attributions: [for (final credit in mapAttributions(attribution)) TextSourceAttribution(credit.label, prependCopyright: false, onTap: () => launchUrl(credit.link))]),
        ],
      ))),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr.cancel)),
        FilledButton(key: const ValueKey('meetupPinUse'), onPressed: pin.value == null ? null : () => Navigator.of(context).pop(pin.value), child: Text(tr.meetupPinUse)),
      ],
    );
  }
}
