import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'dart:math' show pi, sin, cos, atan2;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'config.dart';
import 'package:flutter/services.dart' show rootBundle;

LatLng? turtlePosition;

// ignore: use_key_in_widget_constructors
class MapScreen extends StatefulWidget {
  @override
  // ignore: library_private_types_in_public_api
  _MapScreenState createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  GoogleMapController? mapController;
  bool isLoading = false;
  List<LatLng> currentRoute = [];
  int currentRouteIndex = 0;
  Timer? animationTimer;
  bool isAnimating = false;
  double _turtleRotation = 0; // Track turtle rotation angle

  // For drawing the route
  Set<Polyline> polylines = {};

  // For the turtle marker
  BitmapDescriptor turtleIcon = BitmapDescriptor.defaultMarker;
  Set<Marker> markers = {};

  final ValueNotifier<LatLng?> turtleNotifier = ValueNotifier<LatLng?>(null);

  @override
  void initState() {
    super.initState();
    // Load custom turtle icon
    _loadTurtleIcon();
    // Initialize turtle position
    turtleNotifier.value = LatLng(1.3521, 103.8198);
  }

  Future<void> _loadTurtleIcon() async {
    try {
      // Add the scale parameter to make the image smaller
      final Uint8List imageData = await getBytesFromAsset(
        'Assets/turtle.png',
        96, // Made smaller from 100 to 48
      );
      turtleIcon = BitmapDescriptor.fromBytes(imageData);
      _updateTurtleMarker(LatLng(1.3521, 103.8198));
    } catch (e) {
      debugPrint("Error loading turtle icon: $e");
      turtleIcon = BitmapDescriptor.defaultMarker;
      _updateTurtleMarker(LatLng(1.3521, 103.8198));
    }
  }

  Future<void> _setMapStyle() async {
    if (mapController == null) return;

    try {
      String style = await rootBundle.loadString('assets/map_dark_style.json');
      await mapController!.setMapStyle(style);
      print("Map style applied successfully");
    } catch (e) {
      print("Error applying map style: $e");
    }
  }

  Future<Uint8List> getBytesFromAsset(String path, int width) async {
    ByteData data = await rootBundle.load(path);
    ui.Codec codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(),
      targetWidth: width,
    );
    ui.FrameInfo fi = await codec.getNextFrame();
    return (await fi.image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
  }

  // Get a route using Google Directions API
  Future<void> getDirectionsRoute(LatLng start, LatLng end) async {
    setState(() {
      isLoading = true;
    });

    try {
      // You need to get a Google API key and enable Directions API
      final response = await http.get(
        Uri.parse(
          'https://maps.googleapis.com/maps/api/directions/json?'
          'origin=${start.latitude},${start.longitude}'
          '&destination=${end.latitude},${end.longitude}'
          '&key=$googleApiKey',
        ),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['status'] == 'OK') {
          // Get route coordinates from encoded polyline
          PolylinePoints polylinePoints = PolylinePoints();
          List<PointLatLng> decodedPolylinePoints = polylinePoints
              .decodePolyline(data['routes'][0]['overview_polyline']['points']);

          // Convert to LatLng list
          List<LatLng> routePoints = decodedPolylinePoints
              .map((point) => LatLng(point.latitude, point.longitude))
              .toList();

          // Store route
          currentRoute = routePoints;
          currentRouteIndex = 0;

          // Draw the route
          _drawRoute(routePoints);

          // Update turtle position to start of route
          if (routePoints.isNotEmpty) {
            turtlePosition = routePoints.first;
            turtleNotifier.value = routePoints.first;
            _updateTurtleMarker(routePoints.first);
          }

          // Fit the map to the route
          _fitRouteToMap(routePoints);
        } else {
          debugPrint('Directions API error: ${data['status']}');
        }
      } else {
        debugPrint('Failed to get directions: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('Error getting directions: $e');
    } finally {
      setState(() {
        isLoading = false;
      });
    }
  }

  void _onMapCreated(GoogleMapController controller) {
    mapController = controller;

    // Delay to ensure map is fully loaded before applying style
    Future.delayed(Duration(milliseconds: 200), () {
      _setMapStyle();
    });
  }

  void _updateTurtleMarker(LatLng position) {
    setState(() {
      markers = {
        Marker(
          markerId: MarkerId('turtle'),
          position: position,
          icon: turtleIcon,
          // Add anchor to center the marker on the route line
          anchor: Offset(0.5, 0.5), // Center of the image
          rotation: _turtleRotation, // Add rotation to face direction of travel
          flat: true, // Keep marker flat on the map
          infoWindow: InfoWindow(
            title: 'Turtle',
            snippet:
                '${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)}',
          ),
        ),
      };
    });
  }

  void _drawRoute(List<LatLng> coordinates) {
    setState(() {
      polylines = {
        Polyline(
          polylineId: PolylineId('route'),
          points: coordinates,
          color: Colors.purpleAccent, // Brighter color for dark mode
          width: 5,
        ),
      };
    });
  }

  void _fitRouteToMap(List<LatLng> coordinates) {
    if (coordinates.isEmpty || mapController == null) return;

    double minLat = coordinates.first.latitude;
    double minLng = coordinates.first.longitude;
    double maxLat = coordinates.first.latitude;
    double maxLng = coordinates.first.longitude;

    for (LatLng point in coordinates) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        100, // padding
      ),
    );
  }

  // Animate turtle along route
  void startTurtleAnimation() {
    if (currentRoute.isEmpty || mapController == null) {
      debugPrint("Cannot start animation: route is empty or map not ready");
      return;
    }

    if (isAnimating) {
      debugPrint("Animation already in progress");
      return;
    }

    isAnimating = true;
    currentRouteIndex = 0;

    // Update the notifier with the initial position
    turtleNotifier.value = currentRoute[currentRouteIndex];
    _updateTurtleMarker(currentRoute[currentRouteIndex]);

    // Use a timer for animation
    animationTimer = Timer.periodic(Duration(milliseconds: 500), (timer) {
      if (currentRouteIndex >= currentRoute.length - 1) {
        timer.cancel();
        isAnimating = false;
        return;
      }

      // Move to next point
      currentRouteIndex++;

      // Calculate direction for rotation
      if (currentRouteIndex > 0) {
        final LatLng previous = currentRoute[currentRouteIndex - 1];
        final LatLng current = currentRoute[currentRouteIndex];

        // Calculate bearing (heading) between points
        _turtleRotation = _getBearing(previous, current);
      }

      // Update position
      turtleNotifier.value = currentRoute[currentRouteIndex];
      turtlePosition = currentRoute[currentRouteIndex];
      _updateTurtleMarker(currentRoute[currentRouteIndex]);

      // Follow with camera
      mapController!.animateCamera(
        CameraUpdate.newLatLng(currentRoute[currentRouteIndex]),
      );
    });
  }

  // Calculate bearing between two points for turtle rotation
  double _getBearing(LatLng start, LatLng end) {
    double lat1 = start.latitude * (pi / 180);
    double lng1 = start.longitude * (pi / 180);
    double lat2 = end.latitude * (pi / 180);
    double lng2 = end.longitude * (pi / 180);

    double dLon = lng2 - lng1;
    double y = sin(dLon) * cos(lat2);
    double x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon);
    double bearing = atan2(y, x);

    // Convert from radians to degrees
    bearing = bearing * (180 / pi);
    // Normalize to 0-360
    bearing = (bearing + 360) % 360;

    return bearing;
  }

  @override
  void dispose() {
    animationTimer?.cancel();
    mapController?.dispose();
    super.dispose();
  }

  // Request a route from Singapore to Marina Bay
  void _requestRoute() {
    getDirectionsRoute(
      LatLng(1.3066, 103.8518), // Singapore
      LatLng(1.290270, 103.851959), // Marina Bay
    );
  }

  void _startAnimation() {
    startTurtleAnimation();
  }

  void _debugTurtle() {
    debugPrint("=== TURTLE DEBUG ===");
    debugPrint("Image path: Assets/turtle.png");
    debugPrint("Current position: $turtlePosition");
    debugPrint("Route points: ${currentRoute.length}");
    debugPrint("Current index: $currentRouteIndex");
    debugPrint("Is animating: $isAnimating");

    if (turtlePosition != null) {
      _updateTurtleMarker(turtlePosition!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Turtle Map")),
      body: Stack(
        children: [
          // Missing 'children:' here
          GoogleMap(
            onMapCreated:
                _onMapCreated, // Use your existing method instead of inline
            initialCameraPosition: CameraPosition(
              target: LatLng(1.3521, 103.8198), // Singapore
              zoom: 11.0,
            ),
            markers: markers,
            polylines: polylines,
          ),

          // Fixed position turtle overlay
          ValueListenableBuilder<LatLng?>(
            valueListenable: turtleNotifier,
            builder: (context, position, child) {
              if (position == null) {
                return SizedBox.shrink();
              }

              return Positioned(
                bottom: 100,
                right: 20,
                child: Container(
                  padding: EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Image.asset(
                        'Assets/turtle.png',
                        width: 48,
                        height: 48,
                        errorBuilder: (context, error, stackTrace) {
                          debugPrint("Image error: $error");
                          return Container(
                            width: 48,
                            height: 48,
                            color: Colors.green,
                            child: Center(
                              child: Text("🐢", style: TextStyle(fontSize: 12)),
                            ),
                          );
                        },
                      ),
                      Text(
                        "${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)}",
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          if (isLoading) Center(child: CircularProgressIndicator()),

          // Control buttons
          Positioned(
            bottom: 16,
            left: 16,
            child: FloatingActionButton(
              onPressed: _requestRoute,
              heroTag: "route",
              child: Icon(Icons.route),
            ),
          ),
          Positioned(
            bottom: 16,
            right: 16,
            child: FloatingActionButton(
              onPressed: _startAnimation,
              heroTag: "animate",
              child: Icon(Icons.play_arrow),
            ),
          ),
          Positioned(
            bottom: 16,
            left: 90,
            child: FloatingActionButton(
              onPressed: _debugTurtle,
              backgroundColor: Colors.orange,
              heroTag: "debug",
              child: Icon(Icons.bug_report),
            ),
          ),
        ],
      ),
    );
  }
}
