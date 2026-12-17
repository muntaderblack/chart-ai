import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class Settings {
  String serverUrl;
  String token;
  Settings(this.serverUrl, this.token);

  static Future<Settings> load() async {
    final p = await SharedPreferences.getInstance();
    return Settings(p.getString('serverUrl') ?? '', p.getString('token') ?? '');
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('serverUrl', serverUrl.trim());
    await p.setString('token', token.trim());
  }
}

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class ChartApi {
  final Settings settings;
  ChartApi(this.settings);

  Uri _uri(String path) {
    var base = settings.serverUrl.trim();
    if (base.isEmpty) throw ApiException('حط رابط الخادم من الإعدادات أول.');
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    return Uri.parse('$base$path');
  }

  Map<String, String> get _headers =>
      {'content-type': 'application/json', 'x-app-token': settings.token};

  Future<Analysis> analyze(
    File imageFile, {
    String? symbol,
    String? timeframe,
    double? balance,
    double? riskPercent,
  }) async {
    final bytes = await imageFile.readAsBytes();
    final lower = imageFile.path.toLowerCase();
    final mediaType = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
    final body = jsonEncode({
      'image': base64Encode(bytes),
      'mediaType': mediaType,
      if (symbol != null && symbol.isNotEmpty) 'symbol': symbol,
      if (timeframe != null && timeframe.isNotEmpty) 'timeframe': timeframe,
      if (balance != null) 'balance': balance,
      if (riskPercent != null) 'riskPercent': riskPercent,
    });

    http.Response res;
    try {
      res = await http
          .post(_uri('/analyze'), headers: _headers, body: body)
          .timeout(const Duration(seconds: 150));
    } on SocketException {
      throw ApiException('ما قدرت أوصل للخادم. تأكد من الرابط والإنترنت.');
    } on Exception catch (e) {
      throw ApiException('فشل الاتصال: $e');
    }

    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (res.statusCode == 401) throw ApiException('الرمز السري (Token) غلط.');
    if (res.statusCode != 200) {
      throw ApiException('خطأ من الخادم: ${decoded['error'] ?? res.statusCode}');
    }
    return Analysis.fromJson(Map<String, dynamic>.from(decoded));
  }

  Future<List<NewsItem>> news(String symbol) async {
    final res = await http
        .get(_uri('/news?symbol=${Uri.encodeQueryComponent(symbol)}'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw ApiException('تعذر جلب الأخبار (${res.statusCode})');
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    return (j['items'] as List)
        .whereType<Map>()
        .map((e) => NewsItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}
