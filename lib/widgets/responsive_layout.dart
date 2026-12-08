import 'package:flutter/material.dart';

double responsivePageScale(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  return (width / 390).clamp(0.8, 1.2).toDouble();
}

EdgeInsets responsivePagePadding(
  BuildContext context, {
  double left = 20,
  double top = 0,
  double right = 20,
  double bottom = 0,
}) {
  final scale = responsivePageScale(context);
  return EdgeInsets.fromLTRB(left * scale, top, right * scale, bottom);
}
