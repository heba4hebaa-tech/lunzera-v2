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
  const TrackingPage(
      {super.key,
      required this.apiBaseUrl,
      required this.token,
      required this.orderId});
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
      if (r.statusCode != 200)
        throw Exception((d['message'] ?? 'تعذر جلب التتبع').toString());
      if (mounted)
        setState(() {
          _data = d;
          _error = null;
        });
    } catch (e) {
      if (mounted)
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final courier = data?['courier'] as Map<String, dynamic>?;
    final dest = data?['destination'] as Map<String, dynamic>?;
    final events =
        (data?['events'] as List? ?? []).cast<Map<String, dynamic>>();
    final eta = data?['etaMinutes'];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تتبع الطلب'),
          actions: [
            IconButton(
              tooltip: 'تحديث الحالة',
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: data == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.cloud_off_outlined,
                                size: 44, color: Colors.redAccent),
                            const SizedBox(height: 12),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('إعادة المحاولة'),
                            ),
                          ],
                        ),
                      ),
              )
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Theme.of(context).colorScheme.primary,
                          Theme.of(context).colorScheme.secondary,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 25,
                          backgroundColor: Colors.white.withValues(alpha: .18),
                          child: Icon(
                            data['status'] == 'delivered'
                                ? Icons.task_alt_rounded
                                : Icons.delivery_dining_rounded,
                            color: Colors.white,
                            size: 27,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _statusLabels[data['status']] ??
                                    (data['status'] ?? '').toString(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                eta == null
                                    ? (data['status'] == 'delivered'
                                        ? 'تم تسليم طلبك'
                                        : 'يتم تحديث الحالة تلقائياً')
                                    : 'الوصول المتوقع خلال $eta دقيقة',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: .84),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (courier != null && dest != null)
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                            child: Row(
                              children: [
                                Icon(Icons.map_outlined,
                                    color:
                                        Theme.of(context).colorScheme.primary),
                                const SizedBox(width: 8),
                                const Text('موقع المندوب',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w900)),
                                const Spacer(),
                                Text('مباشر',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        fontWeight: FontWeight.w800)),
                              ],
                            ),
                          ),
                          SizedBox(
                            height: 270,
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
                                  urlTemplate:
                                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                  userAgentPackageName: 'app.lunzera.shop',
                                ),
                                MarkerLayer(markers: [
                                  Marker(
                                    point: LatLng(
                                      (courier['latitude'] as num).toDouble(),
                                      (courier['longitude'] as num).toDouble(),
                                    ),
                                    width: 44,
                                    height: 44,
                                    child: Icon(Icons.delivery_dining_rounded,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        size: 40),
                                  ),
                                  Marker(
                                    point: LatLng(
                                      (dest['latitude'] as num).toDouble(),
                                      (dest['longitude'] as num).toDouble(),
                                    ),
                                    width: 44,
                                    height: 44,
                                    child: const Icon(Icons.location_on_rounded,
                                        color: Colors.black87, size: 40),
                                  ),
                                ]),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  const Text('تحديثات الطلب',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  if (events.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('لا توجد تحديثات إضافية حالياً.',
                            style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: .65))),
                      ),
                    ),
                  ...events.map((e) {
                    final timestamp =
                        DateTime.tryParse((e['created_at'] ?? '').toString());
                    final status = (e['status'] ?? '').toString();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          radius: 18,
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: .10),
                          child: Icon(
                            status == 'delivered'
                                ? Icons.check_rounded
                                : Icons.local_shipping_outlined,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        title: Text(_statusLabels[status] ?? status,
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: timestamp == null
                            ? null
                            : Text(
                                timestamp.toLocal().toString().substring(0, 16),
                                style: const TextStyle(fontSize: 11),
                              ),
                      ),
                    );
                  }),
                ],
              ),
      ),
    );
  }
}
