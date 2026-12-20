import 'package:flutter/material.dart';

// Plus Jakarta Sans is bundled locally (see pubspec.yaml `fonts:`) rather
// than fetched at runtime via the google_fonts package - a slow/blocked
// connection to Google's CDN would otherwise make the whole app silently
// fall back to the platform default font instead of matching the Stitch
// design's weights.
TextStyle _pjs({
  required double fontSize,
  FontWeight fontWeight = FontWeight.w400,
  Color? color,
  double? letterSpacing,
}) {
  return TextStyle(
    fontFamily: 'Plus Jakarta Sans',
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    letterSpacing: letterSpacing,
  );
}

class AppTheme {
  /// Standard iOS spring curve used across dock, spatial drawer, and routing.
  static const Cubic iosSpring = Cubic(0.32, 0.72, 0.0, 1.0);
  // Deep navy, professional: navy is the brand - buttons, the current tab,
  // links, progress and selection - on near-white neutrals. Icon tiles and
  // name circles carry a few soft colours (picked 2026-12-19: navy alone
  // looked dull); amber / red (and a muted green for "paid") are only for
  // status. Depth comes from a fine border plus a very soft shadow
  // (cardShadow), never from gradients or coloured glows. The names are kept
  // from the original indigo design (primaryBlue is now navy) so every screen
  // picks the palette up from here.
  static const Color primaryBlue = Color(0xFF1E3A5F);
  static const Color primaryDark = Color(0xFF172E4C);
  static const Color primaryDarker = Color(0xFF0F2440);
  static const Color primaryLight = Color(0xFFEEF2F7);
  static const Color primarySoft = Color(0xFFDCE4EF);

  // Neutrals: clean, near-white greys with only a breath of warmth - not
  // the cold blue-slate of an office tool, and not beige (tried 2026-11-25,
  // read as dated). Navy stays the one action colour.
  static const Color slateDark = Color(0xFF18181B);
  static const Color slateMedium = Color(0xFF3F3F46);
  static const Color slateLight = Color(0xFF5F5F66);
  static const Color textMuted = Color(0xFF63636A); // 5.1:1+ on white, the page grey and navy tint
  static const Color borderSubtle = Color(0xFFE7E7E4);
  static const Color borderStrong = Color(0xFFD4D4D0);
  static const Color bgSurface = Color(0xFFFAFAFA);
  // Light steps either side of the page: input and row fills, and
  // pressed / sunken areas (once the cool #F8FAFC and #F1F5F9).
  static const Color bgSubtle = Color(0xFFFAFAF9);
  static const Color bgMuted = Color(0xFFEEEEEC);
  static const Color cardBg = Color(0xFFFFFFFF);

  // Status.
  static const Color accentGreen = Color(0xFF15803D);
  static const Color accentGreenBg = Color(0xFFF0FDF4);
  static const Color accentRed = Color(0xFFDC2626);
  static const Color accentRedBg = Color(0xFFFEF2F2);
  static const Color accentAmber = Color(0xFFD97706);
  static const Color accentAmberBg = Color(0xFFFFFBEB);
  static const Color accentGold = Color(0xFFF59E0B);

  // The two contact buttons, in the colours people already know.
  static const Color whatsapp = Color(0xFF1FA855);
  static const Color whatsappBg = Color(0xFFE3F6EA);
  static const Color call = Color(0xFF2563EB);
  static const Color callBg = Color(0xFFE6EEFD);

  // Soft colours for icon tiles, one per kind of thing: teal money, blue
  // people and time, orange spending, violet stock, rose birthdays. Only on
  // small tiles and name circles - buttons, links and tabs stay navy.
  static const Color tintTeal = Color(0xFF0F766E);
  static const Color tintTealBg = Color(0xFFE0F5F1);
  static const Color accentBlue = Color(0xFF2456B8);
  static const Color accentBlueBg = Color(0xFFE6EEFD);
  static const Color accentViolet = Color(0xFF6D3FC0);
  static const Color accentVioletBg = Color(0xFFF0EAFB);
  static const Color accentOrange = Color(0xFFA8480A);
  static const Color accentOrangeBg = Color(0xFFFFF1E3);
  static const Color accentRose = Color(0xFFA8315B);
  static const Color accentRoseBg = Color(0xFFFCE8EF);

  // On the navy takings card.
  static const Color onNavyMuted = Color(0xFFC9D5E5);
  static const Color onNavyLine = Color(0xFF7FB2F0);
  static const Color onNavyGood = Color(0xFF86EFAC);
  static const Color onNavyBad = Color(0xFFFCA5A5);
  static const Color onNavyDue = Color(0xFFFFC46B);

  /// Name circles, picked by name so a person keeps the same colour
  /// everywhere.
  static const List<(Color, Color)> avatarPalette = [
    (accentBlueBg, accentBlue),
    (tintTealBg, tintTeal),
    (accentRoseBg, accentRose),
    (accentOrangeBg, accentOrange),
    (accentVioletBg, accentViolet),
  ];

  /// A person's avatar colours - stable for a given name.
  static (Color, Color) avatarColorsFor(String name) {
    final hash = name.codeUnits.fold<int>(0, (h, c) => (h * 31 + c) & 0x7fffffff);
    return avatarPalette[hash % avatarPalette.length];
  }

  /// The one shadow cards use: barely there, just enough to lift a white
  /// card off the grey page. Pair it with the borderSubtle hairline.
  static List<BoxShadow> get cardShadow => [
        BoxShadow(color: const Color(0xFF101828).withValues(alpha: 0.04), blurRadius: 2, offset: const Offset(0, 1)),
        BoxShadow(color: const Color(0xFF101828).withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 4)),
      ];

  static List<BoxShadow> get shadowSm => [
        BoxShadow(color: slateDark.withValues(alpha: 0.04), blurRadius: 2, offset: const Offset(0, 1)),
        BoxShadow(color: slateDark.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 1)),
      ];

  static List<BoxShadow> get shadowMd => [
        BoxShadow(color: slateDark.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2)),
        BoxShadow(color: slateDark.withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, 4)),
      ];

  /// The ring on a button the keyboard is on. Touch never shows it.
  static WidgetStateProperty<BorderSide?> _focusRing(Color color) => WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused) ? BorderSide(color: color, width: 2) : null);

  static ThemeData get lightTheme {
    final baseTextTheme = ThemeData.light().textTheme.apply(
          fontFamily: 'Plus Jakarta Sans',
          bodyColor: slateDark,
          displayColor: slateDark,
        );

    final textTheme = baseTextTheme.copyWith(
      headlineSmall: _pjs(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: slateDark),
      titleLarge: _pjs(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: slateDark),
      titleMedium: _pjs(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.1, color: slateDark),
      titleSmall: _pjs(fontSize: 13.5, fontWeight: FontWeight.w600, color: slateDark),
      bodyLarge: _pjs(fontSize: 15, fontWeight: FontWeight.w400, color: slateDark),
      bodyMedium: _pjs(fontSize: 14, fontWeight: FontWeight.w400, color: slateMedium),
      bodySmall: _pjs(fontSize: 12.5, fontWeight: FontWeight.w400, color: slateLight),
      labelLarge: _pjs(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.1),
      labelMedium: _pjs(fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: 0.1, color: slateMedium),
    );

    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    const buttonPadding = EdgeInsets.symmetric(horizontal: 22, vertical: 15);

    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: bgSurface,
      splashFactory: InkRipple.splashFactory,
      // Where the keyboard is, on rows and cards.
      focusColor: primaryBlue.withValues(alpha: 0.14),
      expansionTileTheme: const ExpansionTileThemeData(
        expansionAnimationStyle: AnimationStyle(
          duration: Duration(milliseconds: 250),
          reverseDuration: Duration(milliseconds: 180),
          curve: Curves.easeInOutCubic,
        ),
      ),
      colorScheme: ColorScheme.fromSeed(
        seedColor: primaryBlue,
        primary: primaryBlue,
        onPrimary: Colors.white,
        primaryContainer: primaryLight,
        onPrimaryContainer: primaryDarker,
        secondary: slateMedium,
        onSecondary: Colors.white,
        secondaryContainer: bgSurface,
        onSecondaryContainer: slateDark,
        surface: cardBg,
        onSurface: slateDark,
        surfaceContainerHighest: bgSurface,
        // fromSeed tints these lavender and the tertiary pink; the date and
        // time pickers (and any M3 dialog) draw with them.
        surfaceContainerLowest: cardBg,
        surfaceContainerLow: cardBg,
        surfaceContainer: cardBg,
        surfaceContainerHigh: cardBg,
        tertiary: primaryBlue,
        onTertiary: Colors.white,
        tertiaryContainer: primaryLight,
        onTertiaryContainer: primaryDarker,
        outline: borderSubtle,
        outlineVariant: borderSubtle,
        error: accentRed,
        onError: Colors.white,
        errorContainer: accentRedBg,
        onErrorContainer: accentRed,
      ),
      textTheme: textTheme,
      fontFamily: 'Plus Jakarta Sans',
      iconTheme: const IconThemeData(color: slateMedium, size: 22),
      dividerTheme: const DividerThemeData(color: borderSubtle, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: slateDark,
        elevation: 0,
        scrolledUnderElevation: 1,
        shadowColor: slateDark.withValues(alpha: 0.08),
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: _pjs(fontSize: 18, fontWeight: FontWeight.w700, color: slateDark, letterSpacing: -0.2),
        iconTheme: const IconThemeData(color: slateDark),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: borderSubtle, width: 1),
        ),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) return borderSubtle;
            if (states.contains(WidgetState.pressed)) return primaryDarker;
            if (states.contains(WidgetState.hovered)) return primaryDark;
            return primaryBlue;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) return textMuted;
            return Colors.white;
          }),
          overlayColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.08)),
          // Flat: a solid black button needs no shadow to read as the
          // primary action.
          elevation: WidgetStateProperty.all(0),
          shadowColor: WidgetStateProperty.all(Colors.transparent),
          side: _focusRing(onNavyLine),
          shape: WidgetStateProperty.all(buttonShape),
          padding: WidgetStateProperty.all(buttonPadding),
          textStyle: WidgetStateProperty.all(_pjs(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0.1)),
          animationDuration: const Duration(milliseconds: 150),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) return borderSubtle;
            if (states.contains(WidgetState.pressed)) return primaryDarker;
            if (states.contains(WidgetState.hovered)) return primaryDark;
            return primaryBlue;
          }),
          foregroundColor: WidgetStateProperty.all(Colors.white),
          side: _focusRing(onNavyLine),
          shape: WidgetStateProperty.all(buttonShape),
          padding: WidgetStateProperty.all(buttonPadding),
          textStyle: WidgetStateProperty.all(_pjs(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0.1)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed) || states.contains(WidgetState.hovered)) return primaryDark;
            return slateDark;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.hovered)) return primaryLight;
            return Colors.white;
          }),
          overlayColor: WidgetStateProperty.all(primaryBlue.withValues(alpha: 0.04)),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.focused)) return const BorderSide(color: primaryBlue, width: 2);
            if (states.contains(WidgetState.hovered) || states.contains(WidgetState.pressed)) {
              return const BorderSide(color: primaryBlue, width: 1.3);
            }
            return const BorderSide(color: borderSubtle, width: 1.3);
          }),
          shape: WidgetStateProperty.all(buttonShape),
          padding: WidgetStateProperty.all(buttonPadding),
          textStyle: WidgetStateProperty.all(_pjs(fontSize: 14, fontWeight: FontWeight.w600)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.all(primaryBlue),
          overlayColor: WidgetStateProperty.all(primaryLight),
          side: _focusRing(primaryBlue),
          shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
          textStyle: WidgetStateProperty.all(_pjs(fontSize: 14, fontWeight: FontWeight.w600)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.all(slateMedium),
          overlayColor: WidgetStateProperty.all(primaryLight),
          side: _focusRing(primaryBlue),
          shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bgSubtle,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderSubtle, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderSubtle, width: 1),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderSubtle.withValues(alpha: 0.6), width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: primaryBlue, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: accentRed, width: 1.3),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: accentRed, width: 1.6),
        ),
        labelStyle: _pjs(fontSize: 14, color: slateMedium, fontWeight: FontWeight.w500),
        floatingLabelStyle: _pjs(fontSize: 13, color: primaryBlue, fontWeight: FontWeight.w600),
        hintStyle: _pjs(fontSize: 14, color: textMuted),
        errorStyle: _pjs(fontSize: 12, color: accentRed, fontWeight: FontWeight.w500),
        prefixIconColor: slateLight,
        suffixIconColor: slateLight,
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(Colors.white),
          elevation: const WidgetStatePropertyAll(6),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: WidgetStatePropertyAll(slateDark.withValues(alpha: 0.15)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: borderSubtle)),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: Colors.white,
        elevation: 6,
        surfaceTintColor: Colors.transparent,
        shadowColor: slateDark.withValues(alpha: 0.15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: borderSubtle)),
        textStyle: _pjs(fontSize: 14, color: slateDark),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: bgSurface,
        selectedColor: primaryLight,
        disabledColor: bgSurface,
        labelStyle: _pjs(fontSize: 13, fontWeight: FontWeight.w600, color: slateDark),
        secondaryLabelStyle: _pjs(fontSize: 13, fontWeight: FontWeight.w600, color: primaryDark),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        side: const BorderSide(color: borderSubtle),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        elevation: 3,
        surfaceTintColor: Colors.transparent,
        shadowColor: slateDark.withValues(alpha: 0.12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: _pjs(fontSize: 18, fontWeight: FontWeight.w700, color: slateDark),
        contentTextStyle: _pjs(fontSize: 14, color: slateMedium),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: slateDark,
        contentTextStyle: _pjs(fontSize: 14, color: Colors.white, fontWeight: FontWeight.w500),
        actionTextColor: primarySoft,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 6,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: slateDark, borderRadius: BorderRadius.circular(8)),
        textStyle: _pjs(fontSize: 12, color: Colors.white),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? primaryBlue : borderStrong,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? primaryBlue : Colors.white,
        ),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: const BorderSide(color: borderStrong, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? primaryBlue : slateLight,
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: primaryBlue,
        linearTrackColor: primaryLight,
        circularTrackColor: primaryLight,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: primaryBlue,
        unselectedLabelColor: slateLight,
        labelStyle: _pjs(fontSize: 14, fontWeight: FontWeight.w600),
        unselectedLabelStyle: _pjs(fontSize: 14, fontWeight: FontWeight.w500),
        indicatorColor: primaryBlue,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: borderSubtle,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: slateLight,
        textColor: slateDark,
        titleTextStyle: _pjs(fontSize: 14.5, fontWeight: FontWeight.w600, color: slateDark),
        subtitleTextStyle: _pjs(fontSize: 13, color: slateLight),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(slateLight.withValues(alpha: 0.4)),
        radius: const Radius.circular(8),
        thickness: const WidgetStatePropertyAll(6),
      ),
    );
  }
}
