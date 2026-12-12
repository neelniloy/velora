import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' as osm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as g;
import 'package:latlong2/latlong.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

/// Google Maps when the app was built with a key (D-056: MAPS_API_KEY in
/// android/local.properties), else OpenStreetMap. Android only for now:
/// iOS needs the key in AppDelegate, which waits for the iOS build.
final googleMapsProvider = FutureProvider<bool>((ref) async {
  if (kIsWeb || !Platform.isAndroid) return false;
  try {
    return await const MethodChannel(
          'velora/device',
        ).invokeMethod<bool>('hasMapsKey') ??
        false;
  } catch (_) {
    return false;
  }
});

/// One place on a small map: a white-ringed dot in [color].
class PlaceMap extends ConsumerWidget {
  const PlaceMap({
    super.key,
    required this.lat,
    required this.lng,
    required this.color,
    required this.semanticLabel,
    this.zoom = 16,
  });

  final double lat;
  final double lng;
  final Color color;
  final String semanticLabel;
  final double zoom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Until the answer comes (one platform call), nothing: no flash of the
    // wrong map.
    final google = ref.watch(googleMapsProvider).value;
    return Semantics(
      label: semanticLabel,
      child: switch (google) {
        null => const ColoredBox(color: AppColors.panel),
        true => _GoogleView(lat: lat, lng: lng, color: color, zoom: zoom),
        false => _OsmView(lat: lat, lng: lng, color: color, zoom: zoom),
      },
    );
  }
}

class _GoogleView extends StatefulWidget {
  const _GoogleView({
    required this.lat,
    required this.lng,
    required this.color,
    required this.zoom,
  });
  final double lat;
  final double lng;
  final Color color;
  final double zoom;

  @override
  State<_GoogleView> createState() => _GoogleViewState();
}

class _GoogleViewState extends State<_GoogleView> {
  g.BitmapDescriptor? _dot;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_dot == null) _drawDot();
  }

  @override
  void didUpdateWidget(_GoogleView old) {
    super.didUpdateWidget(old);
    if (old.color != widget.color) _drawDot();
  }

  /// The design guide's marker: a dot in the status colour, white ring.
  Future<void> _drawDot() async {
    const size = 24.0; // logical pixels, like the OpenStreetMap marker
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final px = size * dpr;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final center = Offset(px / 2, px / 2);
    c.drawCircle(center, px / 2, Paint()..color = Colors.white);
    c.drawCircle(center, px / 2 - 3 * dpr, Paint()..color = widget.color);
    final img = await rec.endRecording().toImage(px.round(), px.round());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    if (!mounted || bytes == null) return;
    setState(
      () => _dot = g.BitmapDescriptor.bytes(
        bytes.buffer.asUint8List(),
        imagePixelRatio: dpr,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final at = g.LatLng(widget.lat, widget.lng);
    return g.GoogleMap(
      initialCameraPosition: g.CameraPosition(target: at, zoom: widget.zoom),
      markers: {
        if (_dot != null)
          g.Marker(
            markerId: const g.MarkerId('place'),
            position: at,
            icon: _dot!,
            anchor: const Offset(0.5, 0.5),
          ),
      },
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      myLocationButtonEnabled: false,
      compassEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      // Pinch and drag stay on the map, not the page around it.
      gestureRecognizers: {
        Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      },
    );
  }
}

class _OsmView extends StatelessWidget {
  const _OsmView({
    required this.lat,
    required this.lng,
    required this.color,
    required this.zoom,
  });
  final double lat;
  final double lng;
  final Color color;
  final double zoom;

  @override
  Widget build(BuildContext context) {
    final at = LatLng(lat, lng);
    return osm.FlutterMap(
      options: osm.MapOptions(
        initialCenter: at,
        initialZoom: zoom,
        interactionOptions: const osm.InteractionOptions(
          flags: osm.InteractiveFlag.pinchZoom | osm.InteractiveFlag.drag,
        ),
      ),
      children: [
        osm.TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.velora.app',
        ),
        osm.MarkerLayer(
          markers: [
            osm.Marker(
              point: at,
              width: 24,
              height: 24,
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: Shadows.card,
                ),
              ),
            ),
          ],
        ),
        // The credit OpenStreetMap requires. Our own, not
        // SimpleAttributionWidget: its one-line row overflowed at large
        // text sizes; this one wraps.
        Align(
          alignment: Alignment.bottomRight,
          child: Container(
            margin: const EdgeInsets.only(left: Space.x8),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            color: Colors.white.withValues(alpha: 0.85),
            child: Text(
              '© OpenStreetMap contributors',
              textAlign: TextAlign.right,
              style: AppText.caption.copyWith(
                fontSize: 11,
                color: AppColors.fg,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
