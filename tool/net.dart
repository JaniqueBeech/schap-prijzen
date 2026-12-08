// Polite HTTP for the price job: one request at a time per host, a pause
// between requests, an ordinary browser User-Agent without any personal or
// project details, and no cookies or logins.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:brotli/brotli.dart';

const browserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/17.0 Safari/605.1.15';

class Reply {
  final int status;
  final String body;

  /// Redirect target when redirects are not followed.
  final String? location;
  const Reply(this.status, this.body, this.location);

  /// Status 0: no answer (timeout, DNS, refused).
  bool get failed => status == 0;
}

class PoliteClient {
  /// Minimum time between two requests to the same host.
  final Duration gap;
  final Map<String, Duration> perHost;
  final _last = <String, DateTime>{};
  final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..userAgent = browserAgent;

  PoliteClient({
    this.gap = const Duration(milliseconds: 1500),
    this.perHost = const {},
  });

  Future<void> _wait(String host) async {
    final need = perHost[host] ?? gap;
    final last = _last[host];
    if (last != null) {
      final left = need - DateTime.now().difference(last);
      if (left > Duration.zero) await Future<void>.delayed(left);
    }
    _last[host] = DateTime.now();
  }

  Future<Reply> get(
    String url, {
    Map<String, String> headers = const {},
    bool follow = true,
    bool head = false,
  }) async {
    final uri = Uri.parse(url);
    await _wait(uri.host);
    try {
      final req = head ? await _http.headUrl(uri) : await _http.getUrl(uri);
      req.followRedirects = follow;
      req.headers.set('accept-language', 'nl-NL,nl;q=0.9');
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 25));
      final body = head ? '' : await _text(res);
      if (head) await res.drain<void>();
      return Reply(
        res.statusCode,
        body,
        res.headers.value(HttpHeaders.locationHeader),
      );
    } catch (_) {
      return const Reply(0, '', null);
    }
  }

  /// POST a JSON body; same pacing and answers as [get].
  Future<Reply> postJson(
    String url,
    Object body, {
    Map<String, String> headers = const {},
  }) async {
    final uri = Uri.parse(url);
    await _wait(uri.host);
    try {
      final req = await _http.postUrl(uri);
      req.headers.set('accept-language', 'nl-NL,nl;q=0.9');
      req.headers.contentType = ContentType.json;
      headers.forEach(req.headers.set);
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(const Duration(seconds: 25));
      return Reply(res.statusCode, await _text(res), null);
    } catch (_) {
      return const Reply(0, '', null);
    }
  }

  /// The body as text. Some sites (plus.nl) answer in Brotli whatever is
  /// asked for, which HttpClient does not unpack itself.
  static Future<String> _text(HttpClientResponse res) async {
    final bytes = await res
        .fold<BytesBuilder>(BytesBuilder(copy: false), (b, d) => b..add(d))
        .timeout(const Duration(seconds: 25));
    final raw = bytes.takeBytes();
    final br = res.headers.value(HttpHeaders.contentEncodingHeader) == 'br';
    return br
        ? brotli.decodeToString(raw)
        : utf8.decode(raw, allowMalformed: true);
  }

  void close() => _http.close(force: true);
}

/// A bot check page instead of the real one (hoogvliet.nl serves these to
/// scripts). Never try to get past it: treat the page as unknown.
bool isChallenge(String html) =>
    html.contains('<title>Client Challenge') ||
    html.contains('cf-challenge') ||
    html.contains('Toegang geblokkeerd');
