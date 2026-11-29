import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

const Map<String, String> _statusLabels = {
  'pending': 'قيد المراجعة',
  'confirmed': 'تم التأكيد',
  'processing': 'قيد التجهيز',
  'shipped': 'تم الشحن',
  'out_for_delivery': 'في الطريق إليك',
  'accepted': 'المندوب يستلم الطلب',
  'picked_up': 'تم استلام الطلب',
  'delivered': 'تم التسليم',
  'cancelled': 'ملغي',
  'failed_delivery': 'تعذر التسليم',
};

/// Live order tracking: status timeline, ETA and courier position on a map.
class TrackingPage extends StatefulWidget {
  const TrackingPage({super.key, required this.apiBaseUrl, required this.token, required this.orderId});
  final String apiBaseUrl;
  final String token;
  final String orderId;

  @override
  State<TrackingPage> createState() => _TrackingPageState();
}

class _TrackingPageState extends State<TrackingPage> {
  Timer? _timer;
  Map<String, dynamic>? _data;
  String? _error;
  final mapController = MapController();

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 12), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    mapController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await http.get(
        Uri.parse('${widget.apiBaseUrl}/orders/${widget.orderId}/tracking'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      ).timeout(const Duration(seconds: 15));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode != 200) throw Exception((d['message'] ?? 'تعذر جلب التتبع').toString());
      if (mounted) setState(() { _data = d; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final courier = data?['courier'] as Map<String, dynamic>?;
    final dest = data?['destination'] as Map<String, dynamic>?;
    final events = (data?['events'] as List? ?? []).cast<Map<String, dynamic>>();
    final eta = data?['etaMinutes'];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تتبع الطلب')),
        body: data == null
            ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!, textAlign: TextAlign.center))
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Card(
                    child: ListTile(
                      leading: Icon(
                        (data['status'] == 'delivered') ? Icons.check_circle : Icons.local_shipping_outlined,
                        color: const Color(0xFFC21868),
                      ),
                      title: Text(_statusLabels[data['status']] ?? (data['status'] ?? '').toString()),
                      subtitle: Text(
                        eta == null
                            ? (data['status'] == 'delivered' ? 'تم تسليم طلبك' : 'سيتم التحديث تلقائياً')
                            : 'الوصول المتوقع خلال ~$eta دقيقة',
                      ),
                    ),
                  ),
                  if (courier != null && dest != null)
                    SizedBox(
                      height: 300,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: FlutterMap(
                          mapController: mapController,
                          options: MapOptions(
                            initialCenter: LatLng(
                              (courier['latitude'] as num).toDouble(),
                              (courier['longitude'] as num).toDouble(),
                            ),
                            initialZoom: 13,
                          ),
                          children: [
                            TileLayer(
                              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName: 'app.lunzera.shop',
                            ),
                            MarkerLayer(markers: [
                              Marker(
                                point: LatLng((courier['latitude'] as num).toDouble(), (courier['longitude'] as num).toDouble()),
                                width: 44,
                height: 44,
                child: const Icon(Icons.delivery_dining, color: Color(0xFFC21868), size: 40),
                              ),
                              Marker(
                                point: LatLng((dest['latitude'] as num).toDouble(), (dest['longitude'] as num).toDouble()),
                                width: 44,
                height: 44,
                child: const Icon(Icons.location_on, color: Colors.black87, size: 40),
                              ),
                            ]),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),
                  const Text('مسار الطلب', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...events.map((e) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.circle, size: 12, color: Color(0xFFC21868)),
                        title: Text(_statusLabels[e['status']] ?? (e['status'] ?? '').toString()),
                        subtitle: Text(DateTime.tryParse((e['created_at'] ?? '').toString())?.toLocal().toString().substring(0, 16) ?? ''),
                      )),
                ],
              ),
      ),
    );
  }
}
