import 'dart:io';

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';

import '../../core/app_constants.dart';

Future<void> pinHomeWidget(BuildContext context, String androidName) async {
  if (Platform.isAndroid) {
    try {
      await HomeWidget.requestPinWidget(
        androidName: androidName,
        qualifiedAndroidName:
            '${AppConstants.androidApplicationId}.$androidName',
      );
      return;
    } catch (_) {}
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      backgroundColor: AppConstants.card,
      content: Text(
        'On iPhone, long-press the Home or Lock Screen, tap Add Widget, and choose Tap Na QR or Tap Na Card.',
      ),
    ),
  );
}
