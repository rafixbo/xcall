import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:xcall/main.dart';
import 'package:xcall/services/app_state.dart';

void main() {
  testWidgets('XCALL boots to the loading state', (tester) async {
    final state = AppState();
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: const XCallApp(),
      ),
    );
    // Before init() completes the shell shows a loading indicator.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
