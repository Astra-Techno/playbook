import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'visit_logic.dart';
import '../../core/lang.dart';

/// Google Maps is built into the Android and iOS apps only when CI has a Maps key
/// (`--dart-define=MAPS_ON=true`). Without one, the visit sheet keeps "Use my current location".
const mapsOn = bool.fromEnvironment('MAPS_ON');

/// Where the visit should come: the customer moves the map under a fixed pin. The business's
/// travel area shows as a circle, and the spot must be inside it. Pops the chosen spot.
class VisitPinScreen extends StatefulWidget {
  const VisitPinScreen({super.key, this.lat, this.lng, this.placeLat, this.placeLng, this.areaKm, required this.placeName});
  final double? lat;
  final double? lng;
  final Object? placeLat;
  final Object? placeLng;
  final Object? areaKm;
  final String placeName;

  @override
  State<VisitPinScreen> createState() => _VisitPinScreenState();
}

class _VisitPinScreenState extends State<VisitPinScreen> {
  late LatLng _spot;
  LatLng? _place;
  double? _areaKm;

  @override
  void initState() {
    super.initState();
    final pLat = double.tryParse('${widget.placeLat ?? ''}'), pLng = double.tryParse('${widget.placeLng ?? ''}');
    _place = pLat != null && pLng != null ? LatLng(pLat, pLng) : null;
    _areaKm = double.tryParse('${widget.areaKm ?? ''}');
    // Start where the customer is, else at the business, else in the middle of Tamil Nadu.
    _spot = widget.lat != null && widget.lng != null ? LatLng(widget.lat!, widget.lng!) : (_place ?? const LatLng(11.1271, 78.6569));
  }

  @override
  Widget build(BuildContext context) {
    final r = reach(fromLat: widget.placeLat, fromLng: widget.placeLng, lat: _spot.latitude, lng: _spot.longitude, areaKm: widget.areaKm);
    final line = reachLine(r, widget.areaKm);
    final brand = context.brand;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Where should they come?')), backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(target: _spot, zoom: widget.lat != null ? 17 : 13),
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            onCameraMove: (c) => setState(() => _spot = c.target),
            circles: {
              if (_place != null && _areaKm != null)
                Circle(
                  circleId: const CircleId('area'),
                  center: _place!,
                  radius: _areaKm! * 1000,
                  strokeWidth: 2,
                  strokeColor: brand.primary.withValues(alpha: 0.6),
                  fillColor: brand.primary.withValues(alpha: 0.06),
                ),
            },
          ),
          // The pin stays in the middle; its point is the spot.
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 40),
                child: Icon(Icons.location_on, size: 48, color: brand.primary, semanticLabel: 'The spot'),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Move the map so the pin is on your door or gate.'), style: TextStyle(fontWeight: FontWeight.w700)),
              if (line.isNotEmpty) Text(line, style: TextStyle(color: r.inArea ? AppColors.textSecondary : AppColors.error)),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: r.inArea ? () => Navigator.pop(context, (lat: _spot.latitude, lng: _spot.longitude)) : null,
                child: Text(r.inArea ? 'Use this spot' : 'Outside where ${widget.placeName} travels'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
