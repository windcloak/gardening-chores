import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gardening_chores/main.dart';

void main() {
  testWidgets('App builds and displays main screen', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    
    // Verify the app bar is present
    expect(find.text('🌿 Smart Photo Garden'), findsOneWidget);
  });
}

