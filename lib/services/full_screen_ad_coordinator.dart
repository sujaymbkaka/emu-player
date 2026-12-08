class FullScreenAdCoordinator {
  FullScreenAdCoordinator._();

  static bool _isShowing = false;

  static bool acquire() {
    if (_isShowing) return false;
    _isShowing = true;
    return true;
  }

  static void release() => _isShowing = false;
}
