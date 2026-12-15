class CloudNetwork {
  const CloudNetwork({required this.metered, required this.useMeteredData});
  final bool metered, useMeteredData;
  bool allowed({bool allowMetered = false}) =>
      !metered || useMeteredData || allowMetered;
  int get workers => metered ? 2 : 4;
}
