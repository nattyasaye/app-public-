import 'package:flutter/material.dart';

/// Immutable item model shared by Stage 3.6 [DaywellContextMenuButton] and
/// [DaywellActionSheet] menus.
@immutable
class DaywellMenuAction<T> {
  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final bool isDestructive;
  final bool enabled;
  final bool selected;
  final String? semanticLabel;

  const DaywellMenuAction({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.isDestructive = false,
    this.enabled = true,
    this.selected = false,
    this.semanticLabel,
  });
}
