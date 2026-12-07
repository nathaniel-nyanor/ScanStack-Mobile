import 'dart:async';
import 'dart:io';

import 'package:nsd/nsd.dart';

import '../../core/models.dart';
import 'escl_xml.dart';

class EsclDiscovery {
  const EsclDiscovery();

  Future<List<ScannerDevice>> discover({
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final found = <_DiscoveredEntry>[];
    Discovery? httpDiscovery;
    Discovery? httpsDiscovery;

    void collect(Discovery discovery, {required bool isSecure}) {
      for (final service in discovery.services) {
        final entry = _toDiscoveredEntry(service, isSecure: isSecure);
        if (entry != null) {
          found.add(entry);
        }
      }
    }

    try {
      try {
        httpDiscovery = await startDiscovery(
          '_uscan._tcp',
          ipLookupType: IpLookupType.any,
        );
      } catch (_) {
        httpDiscovery = null;
      }

      try {
        httpsDiscovery = await startDiscovery(
          '_uscans._tcp',
          ipLookupType: IpLookupType.any,
        );
      } catch (_) {
        httpsDiscovery = null;
      }

      if (httpDiscovery == null && httpsDiscovery == null) {
        return const [];
      }

      await Future<void>.delayed(timeout);

      if (httpDiscovery != null) {
        collect(httpDiscovery, isSecure: false);
      }
      if (httpsDiscovery != null) {
        collect(httpsDiscovery, isSecure: true);
      }
    } catch (_) {
      return const [];
    } finally {
      if (httpDiscovery != null) {
        try {
          await stopDiscovery(httpDiscovery);
        } catch (_) {}
      }
      if (httpsDiscovery != null) {
        try {
          await stopDiscovery(httpsDiscovery);
        } catch (_) {}
      }
    }

    // Deduplicate by UUID (or host+resource), preferring plain HTTP over HTTPS on LAN.
    final deduped = <String, _DiscoveredEntry>{};
    for (final entry in found) {
      final existing = deduped[entry.dedupeKey];
      if (existing == null || (existing.isSecure && !entry.isSecure)) {
        deduped[entry.dedupeKey] = entry;
      }
    }

    final devices = deduped.values.map((entry) => entry.device).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return devices;
  }

  _DiscoveredEntry? _toDiscoveredEntry(
    Service service, {
    required bool isSecure,
  }) {
    final host = _pickHost(service);
    if (host == null || host.isEmpty) return null;

    final txt = parseMdnsTxtRecord(service.txt);
    final rawRs = txt['rs'];
    final resource = _normalizeResourcePath(rawRs);

    final scheme = isSecure ? 'https' : 'http';
    final defaultPort = isSecure ? 443 : 80;
    final port = service.port ?? defaultPort;

    final baseUri = Uri(
      scheme: scheme,
      host: host,
      port: port == defaultPort ? null : port,
      path: resource.isEmpty ? '' : '/$resource',
    );
    final baseUrl = baseUri.toString();

    final displayName = _pickDisplayName(txt, service, host);
    final uuid = txt['uuid'];
    final dedupeKey = (uuid != null && uuid.isNotEmpty)
        ? 'uuid:$uuid'
        : 'host:$host/$resource';

    return _DiscoveredEntry(
      dedupeKey: dedupeKey,
      isSecure: isSecure,
      device: ScannerDevice(
        id: 'escl:$baseUrl',
        name: displayName,
        sourceType: ScannerSourceType.escl,
        baseUrl: baseUrl,
        host: host,
        isManual: false,
      ),
    );
  }

  String? _pickHost(Service service) {
    final addresses = service.addresses;
    if (addresses != null && addresses.isNotEmpty) {
      final ipv4 = addresses
          .where((addr) => addr.type == InternetAddressType.IPv4)
          .firstOrNull;
      if (ipv4 != null) return ipv4.address;
      return addresses.first.address;
    }
    final host = service.host?.trim();
    if (host == null || host.isEmpty) return null;
    return host.endsWith('.') ? host.substring(0, host.length - 1) : host;
  }

  String _normalizeResourcePath(String? rawRs) {
    if (rawRs == null) return 'eSCL';
    var cleaned = rawRs.trim();
    while (cleaned.startsWith('/')) {
      cleaned = cleaned.substring(1);
    }
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  String _pickDisplayName(
    Map<String, String> txt,
    Service service,
    String host,
  ) {
    final ty = txt['ty'];
    if (ty != null && ty.isNotEmpty) return ty;
    final name = service.name?.trim();
    if (name != null && name.isNotEmpty) return name;
    return host;
  }
}

class _DiscoveredEntry {
  const _DiscoveredEntry({
    required this.dedupeKey,
    required this.isSecure,
    required this.device,
  });

  final String dedupeKey;
  final bool isSecure;
  final ScannerDevice device;
}
