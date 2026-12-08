import 'dart:convert';
import 'dart:io';

import 'net.dart';

/// Un resultado de búsqueda: un listado concreto de un activo (bolsa y moneda) con su último precio.
class PriceQuote {
  final String symbol; // en la fuente; las de CoinGecko llevan el prefijo «cg:»
  final String name;
  final String currency; // moneda del precio (ya normalizada: peniques → libras)
  final double price;
  final DateTime date;
  final String exchange; // «XETRA», «London», «CoinGecko»…
  final String type; // crypto | etf | fund | stock | other
  const PriceQuote({
    required this.symbol,
    required this.name,
    required this.currency,
    required this.price,
    required this.date,
    this.exchange = '',
    this.type = 'other',
  });

  bool get isCrypto => type == 'crypto';
}

/// Fuente de precios. Solo se le envía lo que se busca (ISIN, nombre o símbolo): nada del usuario.
abstract class PriceSource {
  /// Resultados para elegir. [currency]: moneda de la cuenta (se ponen primero los que cotizan en ella).
  /// [crypto]: la cuenta es de cripto (CoinGecko primero).
  Future<List<PriceQuote>> search(String query, {String? currency, bool crypto = false});

  /// Cierres diarios de [symbol] desde [from], en la moneda del listado.
  Future<List<(DateTime, double)>> history(String symbol, DateTime from);

  /// Tipo de cambio diario «1 [from] = x [to]» desde [start].
  Future<List<(DateTime, double)>> fxHistory(String from, String to, DateTime start);
}

// ───────────────────────── HTTP ─────────────────────────

Future<dynamic> _getJson(String url, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (TupuCash)');
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final res = await req.close().timeout(timeout);
    if (res.statusCode != 200) return null;
    return jsonDecode(await readCapped(res, max: 8 * 1024 * 1024).timeout(timeout));
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

// ───────────────────────── Yahoo (fondos, ETF, acciones, divisas) ─────────────────────────

/// Datos públicos de Yahoo Finance (sin clave). Puede dejar de funcionar si Yahoo cambia: siempre queda el precio manual.
class YahooPriceSource implements PriceSource {
  final Duration timeout;
  YahooPriceSource({this.timeout = const Duration(seconds: 15)});

  /// Monedas que Yahoo da en céntimos: GBp/GBX (peniques), ZAc, ILA.
  static (String, double) normalizeCurrency(String raw) => switch (raw) {
        'GBp' || 'GBX' => ('GBP', 0.01),
        'ZAc' => ('ZAR', 0.01),
        'ILA' => ('ILS', 0.01),
        _ => (raw.toUpperCase(), 1.0),
      };

  Future<({String currency, double price, DateTime date, String exchange, List<(DateTime, double)> closes})?> _chart(
      String symbol, String query) async {
    final j = await _getJson('https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(symbol)}?$query&interval=1d', timeout);
    final r = ((j is Map ? j['chart'] : null) as Map?)?['result'] as List?;
    final res = r == null || r.isEmpty ? null : r.first as Map;
    if (res == null) return null;
    final meta = (res['meta'] as Map).cast<String, dynamic>();
    final (cur, factor) = normalizeCurrency(meta['currency'] as String? ?? 'EUR');
    final ts = (res['timestamp'] as List?)?.cast<num>() ?? const [];
    final q = (res['indicators'] as Map?)?['quote'] as List?;
    final closes = (q == null || q.isEmpty ? null : (q.first as Map)['close'] as List?) ?? const [];
    final out = <(DateTime, double)>[];
    for (var i = 0; i < ts.length && i < closes.length; i++) {
      final c = closes[i];
      if (c is num) out.add((_day(DateTime.fromMillisecondsSinceEpoch(ts[i].toInt() * 1000, isUtc: true)), c.toDouble() * factor));
    }
    final rawPrice = (meta['regularMarketPrice'] as num?)?.toDouble();
    final price = rawPrice == null ? (out.isEmpty ? null : out.last.$2) : rawPrice * factor;
    if (price == null) return null;
    final t = meta['regularMarketTime'] as num?;
    final when = t == null ? (out.isEmpty ? DateTime.now() : out.last.$1) : DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000, isUtc: true);
    return (
      currency: cur,
      price: price,
      date: _day(when),
      exchange: (meta['fullExchangeName'] ?? meta['exchangeName'] ?? '') as String,
      closes: out,
    );
  }

  Future<List<Map>> _quotes(String q) async {
    final j = await _getJson('https://query2.finance.yahoo.com/v1/finance/search?q=${Uri.encodeQueryComponent(q)}&quotesCount=10&newsCount=0', timeout);
    return (((j is Map ? j['quotes'] : null) as List?) ?? const []).cast<Map>().where((x) => x['symbol'] is String).toList();
  }

  static String _type(String? quoteType) => switch (quoteType) {
        'ETF' => 'etf',
        'MUTUALFUND' => 'fund',
        'EQUITY' => 'stock',
        'CRYPTOCURRENCY' => 'crypto',
        _ => 'other',
      };

  @override
  Future<List<PriceQuote>> search(String query, {String? currency, bool crypto = false}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final found = <String, Map>{};
    for (final x in await _quotes(q)) {
      found[x['symbol'] as String] = x;
    }
    // Con un ISIN, Yahoo a veces solo da un listado (p. ej. Londres en peniques): se busca también por el nombre
    // para encontrar el de la bolsa en euros (XETRA, Milán, París…).
    final name = found.values.map((x) => (x['longname'] ?? x['shortname']) as String?).whereType<String>().firstOrNull;
    if (name != null && name.toLowerCase() != q.toLowerCase()) {
      for (final x in await _quotes(name)) {
        found.putIfAbsent(x['symbol'] as String, () => x);
      }
    }
    if (found.isEmpty) found[q.toUpperCase()] = {'symbol': q.toUpperCase()}; // puede ser ya un símbolo (SXR8.DE)
    final out = <PriceQuote>[];
    for (final x in found.values.take(8)) {
      final symbol = x['symbol'] as String;
      final c = await _chart(symbol, 'range=5d');
      if (c == null) continue;
      out.add(PriceQuote(
        symbol: symbol,
        name: (x['longname'] ?? x['shortname'] ?? symbol) as String,
        currency: c.currency,
        price: c.price,
        date: c.date,
        exchange: (x['exchDisp'] as String?) ?? c.exchange,
        type: _type(x['quoteType'] as String?),
      ));
    }
    // Primero los que cotizan en la moneda de la cuenta.
    if (currency != null) out.sort((a, b) => (a.currency == currency ? 0 : 1).compareTo(b.currency == currency ? 0 : 1));
    return out;
  }

  @override
  Future<List<(DateTime, double)>> history(String symbol, DateTime from) async {
    final p1 = DateTime.utc(from.year, from.month, from.day).millisecondsSinceEpoch ~/ 1000;
    final p2 = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 86400;
    return (await _chart(symbol, 'period1=$p1&period2=$p2'))?.closes ?? const [];
  }

  @override
  Future<List<(DateTime, double)>> fxHistory(String from, String to, DateTime start) =>
      from == to ? Future.value([(_day(start), 1.0)]) : history('$from$to=X', start);
}

// ───────────────────────── CoinGecko (cripto) ─────────────────────────

/// API pública de CoinGecko (sin clave). Precios ya en la moneda de la cuenta.
class CoinGeckoPriceSource implements PriceSource {
  final Duration timeout;
  CoinGeckoPriceSource({this.timeout = const Duration(seconds: 15)});
  static const _base = 'https://api.coingecko.com/api/v3';

  @override
  Future<List<PriceQuote>> search(String query, {String? currency, bool crypto = false}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final cur = (currency ?? 'EUR').toLowerCase();
    final j = await _getJson('$_base/search?query=${Uri.encodeQueryComponent(q)}', timeout);
    final coins = (((j is Map ? j['coins'] : null) as List?) ?? const []).cast<Map>().take(5).toList();
    if (coins.isEmpty) return const [];
    final ids = coins.map((c) => c['id'] as String).join(',');
    final p = await _getJson('$_base/simple/price?ids=$ids&vs_currencies=$cur&include_last_updated_at=true', timeout);
    if (p is! Map) return const [];
    final out = <PriceQuote>[];
    for (final c in coins) {
      final e = p[c['id']] as Map?;
      final price = (e?[cur] as num?)?.toDouble();
      if (price == null) continue;
      final at = (e?['last_updated_at'] as num?)?.toInt();
      out.add(PriceQuote(
        symbol: 'cg:${c['id']}@$cur',
        name: '${c['name']} (${(c['symbol'] as String).toUpperCase()})',
        currency: cur.toUpperCase(),
        price: price,
        date: _day(at == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(at * 1000)),
        exchange: 'CoinGecko',
        type: 'crypto',
      ));
    }
    return out;
  }

  /// [symbol] `cg:<id>@<moneda>` o `cg:<id>` (euros).
  @override
  Future<List<(DateTime, double)>> history(String symbol, DateTime from) async {
    final raw = symbol.startsWith('cg:') ? symbol.substring(3) : symbol;
    final parts = raw.split('@');
    final cur = (parts.length > 1 ? parts[1] : 'eur').toLowerCase();
    final days = DateTime.now().difference(from).inDays.clamp(1, 365) + 1;
    final j = await _getJson('$_base/coins/${parts[0]}/market_chart?vs_currency=$cur&days=$days&interval=daily', timeout);
    final prices = ((j is Map ? j['prices'] : null) as List?) ?? const [];
    final byDay = <DateTime, double>{};
    for (final x in prices.cast<List>()) {
      byDay[_day(DateTime.fromMillisecondsSinceEpoch((x[0] as num).toInt()))] = (x[1] as num).toDouble();
    }
    return [for (final e in byDay.entries) (e.key, e.value)]..sort((a, b) => a.$1.compareTo(b.$1));
  }

  @override
  Future<List<(DateTime, double)>> fxHistory(String from, String to, DateTime start) async => const [];
}

// ───────────────────────── Las dos juntas ─────────────────────────

/// Fondos/ETF en Yahoo y cripto en CoinGecko. En una cuenta de cripto se buscan primero en CoinGecko.
class CombinedPriceSource implements PriceSource {
  final PriceSource stocks;
  final PriceSource crypto;
  CombinedPriceSource({PriceSource? stocks, PriceSource? crypto})
      : stocks = stocks ?? YahooPriceSource(),
        crypto = crypto ?? CoinGeckoPriceSource();

  static bool looksLikeIsin(String q) => RegExp(r'^[A-Za-z]{2}[A-Za-z0-9]{9}\d$').hasMatch(q.trim());

  @override
  Future<List<PriceQuote>> search(String query, {String? currency, bool crypto = false}) async {
    final isin = looksLikeIsin(query);
    final c = isin ? const <PriceQuote>[] : await this.crypto.search(query, currency: currency).catchError((Object _) => <PriceQuote>[]);
    final s = crypto && c.isNotEmpty ? const <PriceQuote>[] : await stocks.search(query, currency: currency).catchError((Object _) => <PriceQuote>[]);
    // Las «cripto» de Yahoo (BTC-USD…) sobran si ya está CoinGecko.
    final st = c.isEmpty ? s : s.where((q) => !q.isCrypto).toList();
    return crypto ? [...c, ...st] : [...st, ...c];
  }

  @override
  Future<List<(DateTime, double)>> history(String symbol, DateTime from) =>
      symbol.startsWith('cg:') ? crypto.history(symbol, from) : stocks.history(symbol, from);

  @override
  Future<List<(DateTime, double)>> fxHistory(String from, String to, DateTime start) => stocks.fxHistory(from, to, start);
}
