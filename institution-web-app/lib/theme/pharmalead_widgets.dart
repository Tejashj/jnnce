import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pharmalead_theme.dart';
import 'theme_provider.dart';

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final Color? borderColor;
  final BorderRadiusGeometry? borderRadius;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(PharmaLeadSpacing.lg),
    this.margin,
    this.borderColor,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = borderRadius ?? BorderRadius.circular(PharmaLeadRadii.lg);
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  p.surfaceModal.withValues(alpha: 0.92),
                  p.surface.withValues(alpha: 0.96),
                ]
              : [
                  p.surface,
                  p.surfaceElevated,
                ],
        ),
        border: Border.all(
          color: borderColor ?? p.hairlineBorder,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: p.shadowColor,
            blurRadius: isDark ? 16 : 12,
            offset: Offset(0, isDark ? 6 : 3),
          ),
        ],
      ),
      child: child,
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String label;
  final Color? color;
  final IconData? icon;

  const StatusBadge({
    super.key,
    required this.label,
    this.color,
    this.icon,
  });

  Color _resolveSemanticColor(PharmaLeadPalette p) {
    if (color != null) return color!;
    final lower = label.toLowerCase();
    if (lower.contains('hot') ||
        lower.contains('block') ||
        lower.contains('unsafe') ||
        lower.contains('breach') ||
        lower.contains('severe') ||
        lower.contains('schedule x') ||
        lower.contains('critical')) {
      return p.hotCritical;
    }
    if (lower.contains('warm') ||
        lower.contains('caution') ||
        lower.contains('offline') ||
        lower.contains('queued') ||
        lower.contains('otc') ||
        lower.contains('schedule h1')) {
      return p.warmWarning;
    }
    if (lower.contains('verified') ||
        lower.contains('approved') ||
        lower.contains('safe') ||
        lower.contains('compliant') ||
        lower.contains('live')) {
      return p.compliantGreen;
    }
    if (lower.contains('rx') || lower.contains('schedule h')) {
      return p.clinicalTealBright;
    }
    if (lower.contains('cold')) {
      return p.coldMuted;
    }
    return p.infoSky;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = _resolveSemanticColor(p);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(PharmaLeadRadii.pill),
        border: Border.all(color: c.withValues(alpha: isDark ? 0.45 : 0.35), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: c),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: c,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class AnimatedStatTile extends StatefulWidget {
  final String label;
  final String value;
  final String? subtitle;
  final IconData? icon;
  final Color? accentColor;
  final VoidCallback? onTap;

  const AnimatedStatTile({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
    this.icon,
    this.accentColor,
    this.onTap,
  });

  @override
  State<AnimatedStatTile> createState() => _AnimatedStatTileState();
}

class _AnimatedStatTileState extends State<AnimatedStatTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final accent = widget.accentColor ?? p.clinicalTeal;
    final tile = GlassCard(
      padding: const EdgeInsets.all(14),
      borderColor: _hovered ? accent.withValues(alpha: 0.5) : p.hairlineBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 15, color: accent),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  widget.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.15),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            child: Text(
              widget.value,
              key: ValueKey('${widget.label}:${widget.value}'),
              style: PharmaLeadTheme.numericStyle(
                fontSize: 22,
                color: p.textPrimary,
                context: context,
              ),
            ),
          ),
          if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              widget.subtitle!,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: accent),
            ),
          ],
        ],
      ),
    );

    if (widget.onTap == null) {
      return MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: tile,
      );
    }
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        borderRadius: BorderRadius.circular(PharmaLeadRadii.lg),
        onTap: widget.onTap,
        child: tile,
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Color? accentColor;

  const SectionHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final accent = accentColor ?? p.clinicalTealBright;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Icon(icon, size: 18, color: accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 11,
                    color: p.textSecondary,
                  ),
                ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class PageHeaderBar extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const PageHeaderBar({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: PharmaLeadSpacing.lg,
        vertical: PharmaLeadSpacing.md,
      ),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        border: Border(bottom: BorderSide(color: p.hairlineBorder)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: p.clinicalTealBright),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              spacing: 10,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  '·  $subtitle',
                  style: TextStyle(
                    fontSize: 12,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AppBanner extends StatelessWidget {
  final String message;
  final Color? color;
  final IconData icon;
  final VoidCallback? onDismiss;

  const AppBanner({
    super.key,
    required this.message,
    this.color,
    this.icon = Icons.info_outline,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = color ?? p.infoSky;
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      borderColor: c.withValues(alpha: 0.55),
      child: Row(
        children: [
          Icon(icon, size: 16, color: c),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w600),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              icon: Icon(Icons.close, size: 16, color: c),
              onPressed: onDismiss,
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}

class EmptyStateCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const EmptyStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GlassCard(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.clinicalTeal.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 22, color: p.clinicalTealBright),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ThemeModeToggleButton extends ConsumerWidget {
  const ThemeModeToggleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final notifier = ref.read(themeModeProvider.notifier);
    final p = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return PopupMenuButton<ThemeMode>(
      tooltip: 'Theme (${mode.name})',
      icon: Icon(
        mode == ThemeMode.system
            ? Icons.brightness_auto_outlined
            : (isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined),
        color: p.textSecondary,
      ),
      onSelected: notifier.setThemeMode,
      itemBuilder: (ctx) => [
        PopupMenuItem(
          value: ThemeMode.light,
          child: Row(
            children: [
              Icon(
                Icons.light_mode_outlined,
                size: 18,
                color: mode == ThemeMode.light ? p.clinicalTealBright : p.textSecondary,
              ),
              const SizedBox(width: 10),
              const Text('Light Mode'),
              if (mode == ThemeMode.light) ...[
                const Spacer(),
                Icon(Icons.check, size: 16, color: p.clinicalTealBright),
              ],
            ],
          ),
        ),
        PopupMenuItem(
          value: ThemeMode.dark,
          child: Row(
            children: [
              Icon(
                Icons.dark_mode_outlined,
                size: 18,
                color: mode == ThemeMode.dark ? p.clinicalTealBright : p.textSecondary,
              ),
              const SizedBox(width: 10),
              const Text('Dark Mode'),
              if (mode == ThemeMode.dark) ...[
                const Spacer(),
                Icon(Icons.check, size: 16, color: p.clinicalTealBright),
              ],
            ],
          ),
        ),
        PopupMenuItem(
          value: ThemeMode.system,
          child: Row(
            children: [
              Icon(
                Icons.brightness_auto_outlined,
                size: 18,
                color: mode == ThemeMode.system ? p.clinicalTealBright : p.textSecondary,
              ),
              const SizedBox(width: 10),
              const Text('System Default'),
              if (mode == ThemeMode.system) ...[
                const Spacer(),
                Icon(Icons.check, size: 16, color: p.clinicalTealBright),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
