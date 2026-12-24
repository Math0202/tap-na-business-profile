import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import 'owner_home.dart';

Future<void> showDigitalCardPreview(
  BuildContext context, {
  required ProfileData profile,
  String label = 'Digital business card',
  bool showEdit = false,
  String? errorMessage,
  bool offline = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppConstants.backgroundColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) {
      final height = MediaQuery.sizeOf(context).height * 0.92;
      return SizedBox(
        height: height,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppConstants.borderColor(context),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(
                children: [
                  const SizedBox(width: 48),
                  Expanded(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppConstants.textSecondaryColor(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close,
                      color: AppConstants.textColor(context),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: OwnerProfileView(
                profile: profile,
                errorMessage: errorMessage,
                offline: offline,
                showEdit: showEdit,
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 32),
              ),
            ),
          ],
        ),
      );
    },
  );
}
