import 'package:flutter/material.dart';

import '../../core/app_constants.dart';

class EventAvatar extends StatelessWidget {
  const EventAvatar({
    super.key,
    required this.name,
    this.url,
    this.size = 44,
  });

  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final muted = AppConstants.textSecondaryColor(context);
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final imageUrl = (url ?? '').trim();
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: imageUrl.isEmpty
            ? ColoredBox(
                color: AppConstants.elevatedColor(context),
                child: Center(
                  child: Text(
                    initial,
                    style: TextStyle(
                      color: AppConstants.textColor(context),
                      fontWeight: FontWeight.w700,
                      fontSize: size * 0.36,
                    ),
                  ),
                ),
              )
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: AppConstants.elevatedColor(context),
                  child: Center(
                    child: Text(
                      initial,
                      style: TextStyle(
                        color: muted,
                        fontWeight: FontWeight.w700,
                        fontSize: size * 0.36,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class EventLogoMark extends StatelessWidget {
  const EventLogoMark({
    super.key,
    required this.company,
    this.url,
    this.size = 22,
  });

  final String company;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final imageUrl = (url ?? '').trim();
    final border = AppConstants.borderColor(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border),
        color: AppConstants.elevatedColor(context),
      ),
      clipBehavior: Clip.antiAlias,
      child: imageUrl.isEmpty
          ? Center(
              child: Text(
                company.trim().isEmpty ? '?' : company.trim()[0].toUpperCase(),
                style: TextStyle(
                  fontSize: size * 0.45,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textSecondaryColor(context),
                ),
              ),
            )
          : Image.network(
              imageUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Center(
                child: Text(
                  company.trim().isEmpty
                      ? '?'
                      : company.trim()[0].toUpperCase(),
                  style: TextStyle(
                    fontSize: size * 0.45,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.textSecondaryColor(context),
                  ),
                ),
              ),
            ),
    );
  }
}

class EventThumb extends StatelessWidget {
  const EventThumb({
    super.key,
    required this.url,
    this.width = 56,
    this.height = 56,
    this.radius = 12,
    this.fallbackIcon = Icons.image_outlined,
  });

  final String url;
  final double width;
  final double height;
  final double radius;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final muted = AppConstants.textSecondaryColor(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: url.trim().isEmpty
            ? ColoredBox(
                color: AppConstants.elevatedColor(context),
                child: Icon(fallbackIcon, color: muted, size: 22),
              )
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: AppConstants.elevatedColor(context),
                  child: Icon(fallbackIcon, color: muted, size: 22),
                ),
              ),
      ),
    );
  }
}

/// Compact AppBar search field that replaces the page title.
class EventAppBarSearch extends StatelessWidget {
  const EventAppBarSearch({
    super.key,
    required this.controller,
    required this.hintText,
  });

  final TextEditingController controller;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return TextField(
      controller: controller,
      style: TextStyle(color: text, fontSize: 16),
      cursorColor: text,
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: TextStyle(color: muted, fontSize: 15),
        border: InputBorder.none,
        isDense: true,
        prefixIcon: Icon(Icons.search, color: muted, size: 22),
        prefixIconConstraints: const BoxConstraints(minWidth: 36),
      ),
    );
  }
}
