import 'package:flutter/material.dart';

const teal = Color(0xff007f86);
const navy = Color(0xff102d3c);
const pale = Color(0xffe5f3f2);
const muted = Color(0xff627785);
const line = Color(0xffe4eaef);
const canvas = Color(0xfff4f7fa);
const mint = Color(0xffb8ece0);

ThemeData hubTheme() {
  final base = ThemeData(useMaterial3: true, fontFamily: 'Jost');
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: const BorderSide(color: Color(0xffd9e2e8)),
  );
  return base.copyWith(
    colorScheme: ColorScheme.fromSeed(
      seedColor: teal,
    ).copyWith(primary: teal, secondary: navy, surface: Colors.white),
    scaffoldBackgroundColor: canvas,
    textTheme: base.textTheme
        .apply(bodyColor: navy, displayColor: navy)
        .copyWith(
          bodyMedium: const TextStyle(
            fontFamily: 'Jost',
            fontSize: 16,
            color: navy,
            height: 1.45,
          ),
          bodySmall: const TextStyle(
            fontFamily: 'Jost',
            fontSize: 14,
            color: muted,
            height: 1.4,
          ),
          labelLarge: const TextStyle(
            fontFamily: 'Jost',
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
          titleMedium: const TextStyle(
            fontFamily: 'Jost',
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: navy,
          ),
        ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      prefixIconColor: muted,
      suffixIconColor: muted,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: teal, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      labelStyle: const TextStyle(color: muted, fontSize: 15),
      hintStyle: const TextStyle(color: muted, fontSize: 15),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: teal,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: navy,
        minimumSize: const Size(0, 48),
        side: const BorderSide(color: Color(0xffd9e2e8)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: teal,
        textStyle: const TextStyle(
          fontFamily: 'Jost',
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x29102d3c),
      elevation: 1.5,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: navy,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: pale,
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(
          fontFamily: 'Jost',
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.white,
      selectedColor: pale,
      side: const BorderSide(color: line),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      labelStyle: const TextStyle(
        fontFamily: 'Jost',
        fontSize: 14,
        color: navy,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: navy,
      contentTextStyle: const TextStyle(
        fontFamily: 'Jost',
        fontSize: 16,
        color: Colors.white,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

class SectionHeading extends StatelessWidget {
  final String title;
  final String? subtitle, eyebrow;
  final Widget? action;
  const SectionHeading(
    this.title, {
    super.key,
    this.subtitle,
    this.eyebrow,
    this.action,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: LayoutBuilder(
      builder: (context, c) {
        final text = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (eyebrow != null) ...[
              Text(
                eyebrow!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.6,
                  color: teal,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              title,
              style: TextStyle(
                fontSize: c.maxWidth < 600 ? 28 : 34,
                fontWeight: FontWeight.w600,
                letterSpacing: -.8,
                height: 1.2,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 8),
              Text(
                subtitle!,
                style: const TextStyle(fontSize: 16, color: muted),
              ),
            ],
          ],
        );
        return c.maxWidth < 600
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text,
                  if (action != null) ...[const SizedBox(height: 18), action!],
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: text),
                  if (action != null) ...[const SizedBox(width: 24), action!],
                ],
              );
      },
    ),
  );
}

class HubPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  const HubPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.color,
  });
  @override
  Widget build(BuildContext context) => Card(
    color: color,
    child: Padding(padding: padding, child: child),
  );
}

class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  const StatusPill(this.label, {super.key, this.color = teal, this.icon});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class EmptyPanel extends StatelessWidget {
  final String text;
  final String? detail;
  final Widget? action;
  final IconData icon;
  const EmptyPanel(
    this.text, {
    super.key,
    this.detail,
    this.action,
    this.icon = Icons.inbox_outlined,
  });
  @override
  Widget build(BuildContext context) => HubPanel(
    child: SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(
                color: pale,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: teal),
            ),
            const SizedBox(height: 18),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            if (detail != null) ...[
              const SizedBox(height: 8),
              Text(
                detail!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: muted),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    ),
  );
}

class StatCard extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final String? note;
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.note,
  });
  @override
  Widget build(BuildContext context) => HubPanel(
    padding: const EdgeInsets.all(22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: muted, fontSize: 15),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: pale,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 20, color: teal),
            ),
          ],
        ),
        const SizedBox(height: 15),
        Text(
          value,
          style: const TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w600,
            letterSpacing: -.8,
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 4),
          Text(note!, style: const TextStyle(color: muted, fontSize: 13)),
        ],
      ],
    ),
  );
}

class ResponsiveColumns extends StatelessWidget {
  final Widget main, aside;
  final double breakpoint, asideWidth;
  const ResponsiveColumns({
    super.key,
    required this.main,
    required this.aside,
    this.breakpoint = 900,
    this.asideWidth = 330,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, c) => c.maxWidth >= breakpoint
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: main),
              const SizedBox(width: 24),
              SizedBox(width: asideWidth, child: aside),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [main, const SizedBox(height: 24), aside],
          ),
  );
}

class LabelValue extends StatelessWidget {
  final String label, value;
  final IconData? icon;
  const LabelValue(this.label, this.value, {super.key, this.icon});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 19, color: muted),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: muted, fontSize: 15),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    ),
  );
}
