String _pad(int n) => n.toString().padLeft(2, '0');

/// `08/06`, the local day and month, day first in every language.
String dayMonthText(DateTime time) {
  final t = time.toLocal();
  return '${_pad(t.day)}/${_pad(t.month)}';
}

/// `08/06/2025`, the local date, day first in every language.
String dayText(DateTime time) => '${dayMonthText(time)}/${time.toLocal().year}';
