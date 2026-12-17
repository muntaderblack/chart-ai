class NewsItem {
  final String source;
  final String title;
  NewsItem(this.source, this.title);
  factory NewsItem.fromJson(Map<String, dynamic> j) =>
      NewsItem('${j['source'] ?? ''}', '${j['title'] ?? ''}');
}

double? _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
List<String> _strings(dynamic v) => v is List ? v.map((e) => '$e').toList() : <String>[];
List<double> _nums(dynamic v) =>
    v is List ? v.map(_num).whereType<double>().toList() : <double>[];

class Analysis {
  final String symbol;
  final String timeframe;
  final String regime;
  final String bias; // BUY / SELL / WAIT
  final double confidence;
  final String tradeStyle;
  final String entryType;
  final double? entryPrice;
  final double? stopLoss;
  final List<double> takeProfits;
  final double? riskReward;
  final String holdDuration;
  final List<double> support;
  final List<double> resistance;
  final List<String> patterns;
  final List<String> reasoning;
  final String newsImpact;
  final String invalidation;
  final List<String> warnings;
  final List<NewsItem> news;

  Analysis({
    required this.symbol,
    required this.timeframe,
    required this.regime,
    required this.bias,
    required this.confidence,
    required this.tradeStyle,
    required this.entryType,
    required this.entryPrice,
    required this.stopLoss,
    required this.takeProfits,
    required this.riskReward,
    required this.holdDuration,
    required this.support,
    required this.resistance,
    required this.patterns,
    required this.reasoning,
    required this.newsImpact,
    required this.invalidation,
    required this.warnings,
    required this.news,
  });

  factory Analysis.fromJson(Map<String, dynamic> j) {
    final entry = (j['entry'] is Map) ? j['entry'] as Map : const {};
    final levels = (j['key_levels'] is Map) ? j['key_levels'] as Map : const {};
    return Analysis(
      symbol: '${j['symbol'] ?? '?'}',
      timeframe: '${j['timeframe'] ?? '?'}',
      regime: '${j['market_regime'] ?? 'unclear'}',
      bias: '${j['bias'] ?? 'WAIT'}'.toUpperCase(),
      confidence: _num(j['confidence']) ?? 0,
      tradeStyle: '${j['trade_style'] ?? 'none'}',
      entryType: '${entry['type'] ?? 'none'}',
      entryPrice: _num(entry['price']),
      stopLoss: _num(j['stop_loss']),
      takeProfits: _nums(j['take_profits']),
      riskReward: _num(j['risk_reward']),
      holdDuration: '${j['hold_duration'] ?? ''}',
      support: _nums(levels['support']),
      resistance: _nums(levels['resistance']),
      patterns: _strings(j['patterns']),
      reasoning: _strings(j['reasoning']),
      newsImpact: '${j['news_impact'] ?? ''}',
      invalidation: '${j['invalidation'] ?? ''}',
      warnings: _strings(j['warnings']),
      news: (j['_news'] is List)
          ? (j['_news'] as List)
              .whereType<Map>()
              .map((e) => NewsItem.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : <NewsItem>[],
    );
  }
}
