import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import 'event_models.dart';

class EventFeaturePage extends StatelessWidget {
  const EventFeaturePage({
    super.key,
    required this.event,
    required this.feature,
  });

  final EventItem event;
  final EventFeature feature;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        elevation: 0,
        title: Text(
          feature.title,
          style: TextStyle(color: text, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                event.name,
                style: TextStyle(
                  color: muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 28),
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: AppConstants.cardColor(context),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppConstants.borderColor(context),
                    ),
                  ),
                  child: Center(
                    child: TapIcon(feature.icon, size: 32, color: text),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Center(
                child: Text(
                  'Coming soon',
                  style: TextStyle(
                    color: text,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                feature.description,
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 15, height: 1.4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
