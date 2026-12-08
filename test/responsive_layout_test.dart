import 'package:emu_player/widgets/responsive_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('page margins adapt to narrow, default, and wide screens', (
    tester,
  ) async {
    Future<EdgeInsets> paddingForWidth(double width) async {
      late EdgeInsets padding;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: Size(width, 800)),
            child: Builder(
              builder: (context) {
                padding = responsivePagePadding(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      return padding;
    }

    expect((await paddingForWidth(320)).left, closeTo(16.41, 0.01));
    expect((await paddingForWidth(390)).left, 20);
    expect((await paddingForWidth(600)).left, 24);
  });
}
