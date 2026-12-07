import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where each map credit links to. A credit with no entry here links to the OpenStreetMap copyright page.
const _attributionLinks = {
  'Stadia Maps': 'https://stadiamaps.com/attribution/',
  'OpenMapTiles': 'https://openmaptiles.org/',
  'OpenStreetMap': 'https://www.openstreetmap.org/copyright',
};

/// Splits a credit line such as "© Stadia Maps © OpenMapTiles © OpenStreetMap" into one linked credit per source.
List<({String label, Uri link})> mapAttributions(String line) {
  final names = line.split('©').map((n) => n.trim()).where((n) => n.isNotEmpty);
  return [for (final name in names) (label: line.contains('©') ? '© $name' : name, link: Uri.parse(_attributionLinks[name] ?? _attributionLinks['OpenStreetMap']!))];
}

bool validMapCoordinates(double? lat, double? lng) => lat != null && lng != null && lat.isFinite && lng.isFinite && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;

/// Where the rider or courier reported the parcel, oldest first. A buyer's or seller's own position on their proof
/// events is never a delivery location and is left out.
List<DeliveryEvent> carrierLocationEvents(List<DeliveryEvent> events) =>
    events.where((e) => e.fromCarrier && validMapCoordinates(e.lat, e.lng)).toList()..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));

/// Displays actual proof-chain location points; never invents a route or a live position.
class LiveDeliveryMap extends HookWidget {
  const LiveDeliveryMap({super.key, required this.shipment, required this.events});
  final Shipment shipment;
  final List<DeliveryEvent> events;
  @override
  Widget build(BuildContext context) {
    final visible = useState(false);
    final ready = useState(false);
    final controller = useMemoized(MapController.new);
    useEffect(() => controller.dispose, [controller]);
    final points = carrierLocationEvents(events);
    final latest = points.isEmpty ? null : points.last;
    final position = latest == null ? null : LatLng(latest.lat!, latest.lng!);
    useEffect(() {
      if (position != null && ready.value) WidgetsBinding.instance.addPostFrameCallback((_) { controller.move(position, controller.camera.zoom); });
      return null;
    }, [position?.latitude, position?.longitude, ready.value]);
    final trail = points.map((e) => LatLng(e.lat!, e.lng!)).toList();
    const tileUrl = String.fromEnvironment('MAP_TILE_URL', defaultValue: 'https://tiles.stadiamaps.com/tiles/alidade_smooth/{z}/{x}/{y}{r}.png');
    const attribution = String.fromEnvironment('MAP_ATTRIBUTION', defaultValue: '© Stadia Maps © OpenMapTiles © OpenStreetMap');
    return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.deliveryLocation, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Text(position == null ? tr.noDeliveryLocation : '${tr.lastLocationUpdate}: ${DateFormat.yMMMd().add_jm().format(latest!.occurredAt.toLocal())}'),
      if (position != null && !visible.value) ...[
        const SizedBox(height: 8), Text(tr.mapPrivacyExplanation),
        TextButton.icon(onPressed: () => visible.value = true, icon: const Icon(Icons.map_outlined), label: Text(tr.showDeliveryMap)),
      ],
      if (position != null && visible.value) Padding(padding: const EdgeInsets.only(top: 12), child: SizedBox(height: 260, child: ClipRRect(borderRadius: BorderRadius.circular(10), child: FlutterMap(
        mapController: controller, options: MapOptions(initialCenter: position, initialZoom: 14, onMapReady: () => ready.value = true),
        children: [
          // {r} in the tile address is filled with @2x on sharp screens; without retinaMode it is left empty.
          TileLayer(urlTemplate: tileUrl, userAgentPackageName: 'com.cleerpayments.cleer', retinaMode: tileUrl.contains('{r}') && RetinaMode.isHighDensity(context)),
          if (trail.length > 1) PolylineLayer(polylines: [Polyline(points: trail, color: Theme.of(context).colorScheme.primary, strokeWidth: 3)]),
          MarkerLayer(markers: [Marker(point: position, width: 44, height: 44, child: const Icon(Icons.local_shipping, size: 32))]),
          RichAttributionWidget(attributions: [for (final credit in mapAttributions(attribution)) TextSourceAttribution(credit.label, prependCopyright: false, onTap: () => launchUrl(credit.link))]),
        ],
      )))),
    ])));
  }
}
