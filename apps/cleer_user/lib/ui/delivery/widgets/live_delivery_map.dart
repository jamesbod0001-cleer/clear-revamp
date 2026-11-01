import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

bool validMapCoordinates(double? lat, double? lng) => lat != null && lng != null && lat.isFinite && lng.isFinite && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;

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
    final position = validMapCoordinates(shipment.lastLat, shipment.lastLng) ? LatLng(shipment.lastLat!, shipment.lastLng!) : null;
    useEffect(() {
      if (position != null && ready.value) WidgetsBinding.instance.addPostFrameCallback((_) { controller.move(position, controller.camera.zoom); });
      return null;
    }, [position?.latitude, position?.longitude, ready.value]);
    final points = [...events]..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    final trail = points.where((e) => validMapCoordinates(e.lat, e.lng)).map((e) => LatLng(e.lat!, e.lng!)).toList();
    const tileUrl = String.fromEnvironment('MAP_TILE_URL', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
    const attribution = String.fromEnvironment('MAP_ATTRIBUTION', defaultValue: 'OpenStreetMap contributors');
    return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.deliveryLocation, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Text(position == null ? tr.noDeliveryLocation : '${tr.lastLocationUpdate}: ${shipment.lastLocationAt == null ? '—' : DateFormat.yMMMd().add_jm().format(shipment.lastLocationAt!)}'),
      if (position != null && !visible.value) ...[
        const SizedBox(height: 8), Text(tr.mapPrivacyExplanation),
        TextButton.icon(onPressed: () => visible.value = true, icon: const Icon(Icons.map_outlined), label: Text(tr.showDeliveryMap)),
      ],
      if (position != null && visible.value) Padding(padding: const EdgeInsets.only(top: 12), child: SizedBox(height: 260, child: ClipRRect(borderRadius: BorderRadius.circular(10), child: FlutterMap(
        mapController: controller, options: MapOptions(initialCenter: position, initialZoom: 14, onMapReady: () => ready.value = true),
        children: [
          TileLayer(urlTemplate: tileUrl, userAgentPackageName: 'com.cleerpayments.cleer'),
          if (trail.length > 1) PolylineLayer(polylines: [Polyline(points: trail, color: Theme.of(context).colorScheme.primary, strokeWidth: 3)]),
          MarkerLayer(markers: [Marker(point: position, width: 44, height: 44, child: const Icon(Icons.local_shipping, size: 32))]),
          RichAttributionWidget(attributions: [TextSourceAttribution(attribution, onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')))]),
        ],
      )))),
    ])));
  }
}
