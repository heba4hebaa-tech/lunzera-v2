import 'dart:async';
import 'package:flutter/material.dart';

/// Slim notification that slides down from the top of the screen.
class LnmTopToast {
  static void show(BuildContext context, String message, {IconData icon = Icons.check_circle_outline}) {
    final overlay = Overlay.of(context);
    final controller = AnimationController(vsync: overlay, duration: const Duration(milliseconds: 280));
    final curve = CurvedAnimation(parent: controller, curve: Curves.easeOutBack);
    late OverlayEntry entry;
    entry = OverlayEntry(builder: (ctx) => Positioned(
      top: MediaQuery.of(ctx).padding.top + 10,
      left: 16,
      right: 16,
      child: SlideTransition(
        position: curve.drive(Tween<Offset>(begin: const Offset(0, -1.2), end: Offset.zero)),
        child: FadeTransition(
          opacity: curve,
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: BoxDecoration(
                color: const Color(0xFF241A22),
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 18, offset: Offset(0, 6))],
                border: Border.all(color: const Color(0x66D4AF37)),
              ),
              child: Row(children: [
                Icon(icon, color: const Color(0xFF4ADE80), size: 22),
                const SizedBox(width: 10),
                Expanded(child: Text(message, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13))),
              ]),
            ),
          ),
        ),
      ),
    ));
    overlay.insert(entry);
    controller.forward();
    Timer(const Duration(seconds: 2), () async {
      try {
        await controller.reverse();
        entry.remove();
        controller.dispose();
      } catch (_) {}
    });
  }
}
