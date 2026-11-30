import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lunzera_common/lunzera_design_theme.dart';

void main() {
  test('parses published custom colors', () {
    final theme = LunzeraDesignTheme.fromJson({
      'template': 'ivory_editorial',
      'colors': {'primary':'#B88A4A','secondary':'#765C43','background':'#F5F0E7','text':'#241F1A'},
      'customTemplates': [],
    });
    expect(theme.template, 'ivory_editorial');
    expect(theme.primary, const Color(0xFFB88A4A));
    expect(theme.background, const Color(0xFFF5F0E7));
  });

  test('invalid color values safely fall back to Gold Luxe', () {
    final theme = LunzeraDesignTheme.fromJson({'template':'custom','colors':{'primary':'bad'}});
    expect(theme.primary, LunzeraDesignTheme.gold.primary);
    expect(theme.secondary, LunzeraDesignTheme.gold.secondary);
  });

  test('creates a usable Material theme', () {
    final data = LunzeraDesignTheme.gold.toThemeData();
    expect(data.colorScheme.primary, LunzeraDesignTheme.gold.primary);
    expect(data.scaffoldBackgroundColor, LunzeraDesignTheme.gold.background);
    expect(data.cardTheme, isNotNull);
    expect(data.inputDecorationTheme.focusedBorder, isNotNull);
    expect(data.elevatedButtonTheme.style, isNotNull);
    expect(data.navigationBarTheme, isNotNull);
  });
}
