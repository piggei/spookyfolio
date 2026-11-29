/// Represents one authenticated application session.
///
/// A lease never becomes valid again after invalidation.
/// It contains no credentials and performs no network operations.
class ActivitySessionLease {
  bool _valid = true;

  bool get isValid => _valid;

  void invalidate() {
    _valid = false;
  }
}
