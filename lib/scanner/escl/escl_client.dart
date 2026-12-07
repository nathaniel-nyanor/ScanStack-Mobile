import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/models.dart';
import 'escl_xml.dart';

class EsclClient {
  EsclClient({
    http.Client? httpClient,
    Uuid? uuid,
    Duration? requestTimeout,
  })  : _http = httpClient ?? _createDefaultClient(),
        _uuid = uuid ?? const Uuid(),
        _requestTimeout = requestTimeout ?? const Duration(seconds: 25);

  final http.Client _http;
  final Uuid _uuid;
  final Duration _requestTimeout;

  static http.Client _createDefaultClient() {
    final io = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      // Many local AirScan / eSCL scanners expose self-signed TLS certs on _uscans._tcp.
      ..badCertificateCallback = (cert, host, port) => true;
    return IOClient(io);
  }

  Future<EsclParsedCapabilities> fetchCapabilities(String baseUrl) async {
    final uri = Uri.parse('${_trimTrailingSlash(baseUrl)}/ScannerCapabilities');
    final http.Response response;
    try {
      response = await _http.get(uri).timeout(_requestTimeout);
    } on TimeoutException catch (error) {
      throw ScanStackException(
        ScannerErrorCode.disconnected,
        'Timed out connecting to scanner at ${uri.host}.',
        details: error,
      );
    } on SocketException catch (error) {
      throw ScanStackException(
        ScannerErrorCode.noScanner,
        'Could not reach scanner at ${uri.host}.',
        details: error,
      );
    } on http.ClientException catch (error) {
      throw ScanStackException(
        ScannerErrorCode.disconnected,
        'Failed to contact scanner at ${uri.host}: ${error.message}',
        details: error,
      );
    }

    if (response.statusCode == 503) {
      throw const ScanStackException(
        ScannerErrorCode.busy,
        'The scanner is currently busy.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ScanStackException(
        ScannerErrorCode.scanFailed,
        'Scanner capabilities request failed (HTTP ${response.statusCode}).',
      );
    }

    return parseEsclCapabilities(response.body);
  }

  Future<List<String>> scanPages(
    String baseUrl,
    ScanSettings settings,
    DeviceCapabilities capabilities,
    Directory tempDir, {
    int maxPages = 50,
    Duration retryDelay = const Duration(milliseconds: 500),
  }) async {
    await tempDir.create(recursive: true);

    final normalizedBase = _trimTrailingSlash(baseUrl);
    final createJobUri = Uri.parse('$normalizedBase/ScanJobs');
    final bodyXml = buildEsclScanSettingsXml(settings, capabilities);

    final http.Response jobResponse;
    try {
      jobResponse = await _http
          .post(
            createJobUri,
            headers: const {'Content-Type': 'text/xml; charset=utf-8'},
            body: bodyXml,
          )
          .timeout(_requestTimeout);
    } on TimeoutException catch (error) {
      throw ScanStackException(
        ScannerErrorCode.disconnected,
        'Timed out starting scan job.',
        details: error,
      );
    } on SocketException catch (error) {
      throw ScanStackException(
        ScannerErrorCode.disconnected,
        'Lost connection to scanner.',
        details: error,
      );
    } on http.ClientException catch (error) {
      throw ScanStackException(
        ScannerErrorCode.disconnected,
        'Failed to start scan job: ${error.message}',
        details: error,
      );
    }

    if (jobResponse.statusCode == 503) {
      throw const ScanStackException(
        ScannerErrorCode.busy,
        'The scanner is busy. Wait for the current job to finish.',
      );
    }
    if (jobResponse.statusCode == 409) {
      throw const ScanStackException(
        ScannerErrorCode.unsupportedSetting,
        'The scanner rejected one or more scan settings.',
      );
    }
    if (jobResponse.statusCode < 200 || jobResponse.statusCode >= 300) {
      throw ScanStackException(
        ScannerErrorCode.scanFailed,
        'Scanner refused scan job (HTTP ${jobResponse.statusCode}).',
      );
    }

    final location = jobResponse.headers['location']?.trim();
    if (location == null || location.isEmpty) {
      throw const ScanStackException(
        ScannerErrorCode.scanFailed,
        'Scanner did not provide a scan job Location header.',
      );
    }
    final jobUri = Uri.parse('$normalizedBase/').resolve(location);

    final pages = <String>[];
    final isFeeder = settings.inputSource == EsclInputSource.feeder &&
        capabilities.inputSources.contains(EsclInputSource.feeder);
    var completedCleanly = false;

    try {
      while (pages.length < maxPages) {
        final nextUri = _appendPathSegment(jobUri, 'NextDocument');
        final docResponse = await _getNextDocumentWithRetry(nextUri, retryDelay);

        if (docResponse.statusCode == 404 || docResponse.statusCode == 204) {
          if (pages.isEmpty) {
            throw const ScanStackException(
              ScannerErrorCode.scanFailed,
              'Scanner reported no document available (check paper in tray/feeder).',
            );
          }
          completedCleanly = true;
          break;
        }

        if (docResponse.statusCode == 503) {
          throw const ScanStackException(
            ScannerErrorCode.busy,
            'The scanner remained busy while preparing the page.',
          );
        }

        if (docResponse.statusCode < 200 || docResponse.statusCode >= 300) {
          throw ScanStackException(
            ScannerErrorCode.scanFailed,
            'Failed downloading scanned page (HTTP ${docResponse.statusCode}).',
          );
        }

        final bytes = docResponse.bodyBytes;
        if (bytes.isEmpty) {
          throw const ScanStackException(
            ScannerErrorCode.scanFailed,
            'Scanner returned an empty image payload.',
          );
        }

        final ext = _inferImageExtension(
          docResponse.headers['content-type'],
          bytes,
        );
        final outFile = File(p.join(tempDir.path, '${_uuid.v4()}$ext'));
        await outFile.writeAsBytes(bytes, flush: true);
        pages.add(outFile.path);

        if (!isFeeder) {
          completedCleanly = true;
          break;
        }
      }
      return pages;
    } finally {
      if (!completedCleanly) {
        try {
          await _http.delete(jobUri).timeout(const Duration(seconds: 3));
        } catch (_) {
          // Best-effort cleanup of incomplete scan job.
        }
      }
    }
  }

  Future<http.Response> _getNextDocumentWithRetry(
    Uri nextUri,
    Duration retryDelay,
  ) async {
    const maxAttempts = 7; // initial + up to 6 retries on 503
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final http.Response response;
      try {
        response = await _http.get(nextUri).timeout(_requestTimeout);
      } on TimeoutException catch (error) {
        throw ScanStackException(
          ScannerErrorCode.disconnected,
          'Timed out waiting for scanned page.',
          details: error,
        );
      } on SocketException catch (error) {
        throw ScanStackException(
          ScannerErrorCode.disconnected,
          'Scanner disconnected during scan.',
          details: error,
        );
      } on http.ClientException catch (error) {
        throw ScanStackException(
          ScannerErrorCode.disconnected,
          'Connection error during scan: ${error.message}',
          details: error,
        );
      }

      if (response.statusCode != 503 || attempt == maxAttempts - 1) {
        return response;
      }
      await Future<void>.delayed(retryDelay);
    }
    throw const ScanStackException(
      ScannerErrorCode.busy,
      'The scanner is busy.',
    );
  }

  Uri _appendPathSegment(Uri base, String segment) {
    final path = base.path.endsWith('/')
        ? '${base.path}$segment'
        : '${base.path}/$segment';
    return base.replace(path: path);
  }

  String _inferImageExtension(String? contentType, List<int> bytes) {
    final ct = contentType?.toLowerCase() ?? '';
    if (ct.contains('png')) return '.png';
    if (ct.contains('jpeg') || ct.contains('jpg')) return '.jpg';
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return '.png';
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      return '.jpg';
    }
    return '.jpg';
  }

  String _trimTrailingSlash(String url) {
    var result = url.trim();
    while (result.endsWith('/') && result.length > 1) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  void close() => _http.close();
}
