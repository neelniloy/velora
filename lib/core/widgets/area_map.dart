import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as osm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as g;
import 'package:latlong2/latlong.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';
import 'place_map.dart' show googleMapsProvider;

/// An outline (an area's boundary) on a small map, fitted to it: Google
/// Maps when the app has a key, else OpenStreetMap (like [PlaceMap]).
/// [points] are the corners, `(lat, lng)`, not closed.
class AreaMap extends ConsumerWidget {
  const AreaMap({super.key, required this.points, required this.semanticLabel});

  final List<({double lat, double lng})> points;
  final String semanticLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final google = ref.watch(googleMapsProvider).value;
    final pts = [for (final p in points) LatLng(p.lat, p.lng)];
    return Semantics(
      label: semanticLabel,
      child: switch (google) {
        null => const ColoredBox(color: AppColors.panel),
        true => _GoogleArea(points: pts),
        false => _OsmArea(points: pts),
      },
    );
  }
}

final _fill = AppColors.primary.withValues(alpha: 0.2);
const _pad = 24.0;

class _GoogleArea extends StatelessWidget {
  const _GoogleArea({required this.points});
  final List<LatLng> points;

  @override
  Widget build(BuildContext context) {
    final pts = [for (final p in points) g.LatLng(p.latitude, p.longitude)];
    final lats = points.map((p) => p.latitude);
    final lngs = points.map((p) => p.longitude);
    final bounds = g.LatLngBounds(
      southwest: g.LatLng(lats.reduce(math.min), lngs.reduce(math.min)),
      northeast: g.LatLng(lats.reduce(math.max), lngs.reduce(math.max)),
    );
    return g.GoogleMap(
      initialCameraPosition: g.CameraPosition(
        target: g.LatLng(
          (bounds.southwest.latitude + bounds.northeast.latitude) / 2,
          (bounds.southwest.longitude + bounds.northeast.longitude) / 2,
        ),
        zoom: 14,
      ),
      // Fit once the map knows its size.
      onMapCreated: (c) => Future<void>.delayed(
        const Duration(milliseconds: 300),
        () => c.moveCamera(g.CameraUpdate.newLatLngBounds(bounds, _pad)),
      ).catchError((_) {}),
      polygons: {
        g.Polygon(
          polygonId: const g.PolygonId('area'),
          points: pts,
          strokeColor: AppColors.primary,
          strokeWidth: 2,
          fillColor: _fill,
        ),
      },
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      myLocationButtonEnabled: false,
      compassEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      gestureRecognizers: {
        Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      },
    );
  }
}

class _OsmArea extends StatelessWidget {
  const _OsmArea({required this.points});
  final List<LatLng> points;

  @override
  Widget build(BuildContext context) {
    return osm.FlutterMap(
      options: osm.MapOptions(
        initialCameraFit: osm.CameraFit.bounds(
          bounds: osm.LatLngBounds.fromPoints(points),
          padding: const EdgeInsets.all(_pad),
        ),
        interactionOptions: const osm.InteractionOptions(
          flags: osm.InteractiveFlag.pinchZoom | osm.InteractiveFlag.drag,
        ),
      ),
      children: [
        osm.TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.velora.app',
        ),
        osm.PolygonLayer(
          polygons: [
            osm.Polygon(
              points: points,
              color: _fill,
              borderColor: AppColors.primary,
              borderStrokeWidth: 2,
            ),
          ],
        ),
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
