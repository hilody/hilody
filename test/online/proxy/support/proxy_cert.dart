import 'dart:convert';
import 'dart:io';

/// A self-signed certificate for the proxy tests, with the names the
/// fixtures use as subject alternative names. Test-only and trusted nowhere
/// else: the key protects nothing. Held as constants so it loads the same
/// way from any working directory.
const proxyTestCertPem = '''
-----BEGIN CERTIFICATE-----
MIIDijCCAnKgAwIBAgIUSyk6bURa8OlwU+jXf6krmTIT6E8wDQYJKoZIhvcNAQEL
BQAwHjEcMBoGA1UEAwwTc3RyZWFtLmV4YW1wbGUudGVzdDAgFw0yNjExMjkxNTU3
MTFaGA8yMTI2MTEwNTE1NTcxMVowHjEcMBoGA1UEAwwTc3RyZWFtLmV4YW1wbGUu
dGVzdDCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAL2F2W9SOmRjyBci
8V1qepQ4s2Cj0/+4N9E936f6iC1fGtXdB7pH4kZMTjEZqumZII2qBH/GxXnYbKbj
0z8seGeCPYcRbiZuVtleMxELZjqgmMncZ6GHtQmdRp61D4dTVLOt/fEbfPrWqNPA
bsUZx/ZySzEqxaCkp5K+RCBmGAfiat4UA+DK/Chu1NaVIKmdt7Za277BhXdyd0il
8D27fDcnA5J4c8wtyEcaOsq1f9XbyFCgcVGr80SE7BkLnmeoX50oJ6yUjf3z70Mx
uzZlTh/4wKRV/cK1lyShB5ONxV+2gD3CUfN7uwPbeFSiuAxTrbCXo5sxvB5L3QEx
c56dR6UCAwEAAaOBvTCBujAdBgNVHQ4EFgQU27PPoROwNTI2uaE12EeAr8N/YPgw
HwYDVR0jBBgwFoAU27PPoROwNTI2uaE12EeAr8N/YPgwDwYDVR0TAQH/BAUwAwEB
/zBnBgNVHREEYDBeghNzdHJlYW0uZXhhbXBsZS50ZXN0ghBjZG4uZXhhbXBsZS50
ZXN0ghJvdGhlci5leGFtcGxlLnRlc3SCEGxhbi5leGFtcGxlLnRlc3SCCWxvY2Fs
aG9zdIcEfwAAATANBgkqhkiG9w0BAQsFAAOCAQEAj6i0xLL7Lx3d5s1RZ8TENYvL
Lb62j1s9QkDY/cnwdaOmP1HraGZN0a3lWN4BOOr1bfO+3bF2jT4h1JbIciUj3KLd
fIbzE9V6JFT+cSTuFR/Xum7zGFv/I1mBYc+MwVZEWPmAJp7gTzHfzT1sGQbQx95f
YEg1sw91F0tr+3p3LnAnzClwUWqAPYC05mVzD3aO8KENqKPif/a/amAd+JD+4ndl
v1E8lPhLeS/mbUxuRqEvavRCaGeqnt/sL3I/dI+AtmANZe1hkDAns97WadAlmqAb
+/yf8hdcHJeyxdhWtldNjCf2Iw2NozNsQSII2YCIunvBQxzj7w0jYl4FXts4dQ==
-----END CERTIFICATE-----
''';

/// The private key of [proxyTestCertPem].
const proxyTestKeyPem = '''
-----BEGIN PRIVATE KEY-----
MIIEvwIBADANBgkqhkiG9w0BAQEFAASCBKkwggSlAgEAAoIBAQC9hdlvUjpkY8gX
IvFdanqUOLNgo9P/uDfRPd+n+ogtXxrV3Qe6R+JGTE4xGarpmSCNqgR/xsV52Gym
49M/LHhngj2HEW4mblbZXjMRC2Y6oJjJ3Gehh7UJnUaetQ+HU1Szrf3xG3z61qjT
wG7FGcf2cksxKsWgpKeSvkQgZhgH4mreFAPgyvwobtTWlSCpnbe2Wtu+wYV3cndI
pfA9u3w3JwOSeHPMLchHGjrKtX/V28hQoHFRq/NEhOwZC55nqF+dKCeslI398+9D
Mbs2ZU4f+MCkVf3CtZckoQeTjcVftoA9wlHze7sD23hUorgMU62wl6ObMbweS90B
MXOenUelAgMBAAECggEAIwlwa+HX/TCsMEjLtdEmRaog0UwgOG2CViq54whQLhEf
uStSTygUZxoat32PCP3/1Gi6ybOB1PeDiKvkJRDv1nTvsn1wr2alJCzDxJImrU58
yI64Utavi445nMQM0aAAb/JJ2M3T4lyWXAU+hS4xtzgkefu2Cu99skV9+z5ckXJC
iDDw2gFro+up4WAO6qNmK9v994uCXctJnMSTPcXZAP5IErTZXuPSimyB47hvD76S
fKAOdE9HXnqgnDm8kUU9xmVSGP8NXNhiKjSZK25gRxRa74SKyTRInSE/cpbd/P+Y
y2B7VUC3N0ZnlWwrXxOgKWQueXtR1rOgVXvh0gFSuQKBgQD2pPxrUv6Jqwpq5eOL
BH6pBHK/CG91K1nF8S/JRpzhwMqM3j2Y7Tu9zYU3WG7Kdv8clEPnKq2UPNWRmEKW
8y8b7DAyncls8rjfR+6pfbRvNZfhuxlIhahIUPGyr66eRLiv/0dnuFWZNcZEHVd3
aSamMvFvs0yfZAujHsMxnvVILQKBgQDEtjCo74m8/ZbVREyZs/f81x91lmOaYKb4
aNzuaPq4N1Cyy/BZw7M9e07zsIRWW57+gasEr2wKS5Gkvqfe5ujxjCCS2KrC+jdb
+NDjT1Enp6SuKv96j9dc4T4N+kSCagpdDT9vq2oTHsTFq4ROejH8AFP8P0qAMGRe
Dk/ozYHwWQKBgQDNePMEYfbFL6WVGoEufgcavSbuuJNJ9Fxsh5o8vsPRWnAjXL3K
GdCMNZwGWHir2Oh8oZPUD/zdIrT0/vhykpMrWt9oO4Tja23SLTXJI3zerLIkDl9o
yFhCLpS8PJlnJm8Jx8xvvuQop+DNO/hy9TmKeaQjXya1Hn6HXQhV3UwP3QKBgQCf
rcD8MU3e4v8gaYvArQ1d6gZ4fjamJ1UCiqTkxsTW6tgP+2pEg46pFsJ1IFGchE0h
DYMUj42lIci9MaK1Vz26beQ3L7gWA+USPHzcOBOJnBUa6H5wL/lDRPgJgqFAN/Hn
rQxUipHVqYFTcDI7Pgf7Jw0F0x6XxjCDBR0qvj9/KQKBgQDK/bpR3IKzuZNMylpi
oRFKXX9+iMlZqfZCTgt6It6atmKEmjI+Ds47Ba3m83qY5SC1ud8MlAaL/lDX8aev
juv+Te1ULc+dHi5F6iOE2j6FLTUeWSoTPms91EZUxetg41IAbiOl3mSDZwIeuoD7
fM8LMOq0qBngJtDsefYZ1O0gNw==
-----END PRIVATE KEY-----
''';

/// What an https fixture server presents.
SecurityContext proxyServerContext() => SecurityContext()
  ..useCertificateChainBytes(utf8.encode(proxyTestCertPem))
  ..usePrivateKeyBytes(utf8.encode(proxyTestKeyPem));

/// What the client under test trusts: this certificate and nothing else.
SecurityContext proxyTrustContext() =>
    SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(utf8.encode(proxyTestCertPem));
