import 'package:flutter/material.dart';
import 'package:kazumi/pico/pico.dart';

/// The app's side navigation.
///
/// Anywhere but on PICO this is the [NavigationRail] upstream builds, with the arguments it
/// gives. On PICO the same places are laid out for eyes: every place keeps its name under its
/// icon, and they sit together on a plate half-way up the window, where a wearer looks, instead
/// of at the bottom, where a thumb reaches.
Widget picoNavigationRail({
  required Color backgroundColor,
  required double groupAlignment,
  required Widget leading,
  required NavigationRailLabelType labelType,
  required List<NavigationRailDestination> destinations,
  required int selectedIndex,
  required ValueChanged<int> onDestinationSelected,
}) {
  if (!Pico.available) {
    return NavigationRail(
      backgroundColor: backgroundColor,
      groupAlignment: groupAlignment,
      leading: leading,
      labelType: labelType,
      destinations: destinations,
      selectedIndex: selectedIndex,
      onDestinationSelected: onDestinationSelected,
    );
  }
  return _PicoRail(
    backgroundColor: backgroundColor,
    leading: leading,
    destinations: destinations,
    selectedIndex: selectedIndex,
    onDestinationSelected: onDestinationSelected,
  );
}

class _PicoRail extends StatelessWidget {
  const _PicoRail({
    required this.backgroundColor,
    required this.leading,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  static const _width = 88.0;

  final Color backgroundColor;
  final Widget leading;
  final List<NavigationRailDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    return Container(
      width: _width,
      color: backgroundColor,
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          leading,
          const Spacer(),
          Material(
            color: colours.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(28),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, destination) in destinations.indexed)
                    _PicoRailPlace(
                      destination: destination,
                      selected: index == selectedIndex,
                      onPressed: () => onDestinationSelected(index),
                    ),
                ],
              ),
            ),
          ),
          // As much room below the plate as the search button takes above it.
          const Spacer(),
          const SizedBox(height: 56),
        ],
      ),
    );
  }
}

class _PicoRailPlace extends StatelessWidget {
  const _PicoRailPlace({required this.destination, required this.selected, required this.onPressed});

  final NavigationRailDestination destination;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = selected ? theme.colorScheme.onSurface : theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onPressed,
      child: SizedBox(
        width: 72,
        height: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 56,
              height: 32,
              decoration: BoxDecoration(
                color: selected ? theme.colorScheme.secondaryContainer : null,
                borderRadius: BorderRadius.circular(16),
              ),
              child: IconTheme.merge(
                data: IconThemeData(color: colour),
                child: selected ? destination.selectedIcon : destination.icon,
              ),
            ),
            const SizedBox(height: 4),
            DefaultTextStyle.merge(
              style: theme.textTheme.labelMedium?.copyWith(color: colour),
              child: destination.label,
            ),
          ],
        ),
      ),
    );
  }
}
