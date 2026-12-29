import '../models/episode.dart';

/// One season page as the extension lists it.
typedef AniyomiSeasonRef = ({String url, String title});

/// Joins the seasons of a season-aware Aniyomi source into one episode list.
///
/// Such an extension returns only the first season for the show itself and
/// lists each further season as its own page. This loads those pages and
/// returns S1 E1 … S2 E1 … with [Episode.season] set, which is what the season
/// picker, the AniList pages and playback all read.
abstract final class AniyomiSeasons {
  /// Opening a show and then playing asks for the same list several times; a
  /// long show has 20+ season pages, so a finished list is kept briefly.
  static const Duration keepFor = Duration(minutes: 10);

  /// Seasons loaded side by side.
  static const int _parallel = 2;

  static final Map<String, ({DateTime at, List<Episode> episodes})> _cache = {};
  static final Map<String, Future<List<Episode>>> _running = {};

  /// Forgets every kept list (pull-to-refresh).
  static void clearCache() => _cache.clear();

  /// [fetchEpisodes] gets a season's url, or null for the show itself; both
  /// callbacks answer null when the call FAILED (as opposed to "none").
  static Future<List<Episode>> load({
    required String cacheKey,
    required Future<List<Episode>?> Function(String? seasonUrl) fetchEpisodes,
    required Future<List<AniyomiSeasonRef>?> Function() fetchSeasons,
  }) {
    final kept = _cache[cacheKey];
    if (kept != null && DateTime.now().difference(kept.at) < keepFor) {
      return Future.value(kept.episodes);
    }
    return _running[cacheKey] ??= _load(
      cacheKey,
      fetchEpisodes,
      fetchSeasons,
    ).whenComplete(() {
      _running.remove(cacheKey);
    });
  }

  static Future<List<Episode>> _load(
    String cacheKey,
    Future<List<Episode>?> Function(String? seasonUrl) fetchEpisodes,
    Future<List<AniyomiSeasonRef>?> Function() fetchSeasons,
  ) async {
    final baseCall = fetchEpisodes(null);
    final seasonCall = fetchSeasons();
    final base = await baseCall ?? const <Episode>[];
    final seasons = numberedSeasons(await seasonCall ?? const []);
    // No seasons, or only one: the show's own list is already complete.
    if (seasons.length < 2) return base;

    final lists = List<List<Episode>?>.filled(seasons.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < seasons.length) {
        final i = next++;
        lists[i] =
            await fetchEpisodes(seasons[i].url) ??
            await fetchEpisodes(seasons[i].url);
      }
    }

    await Future.wait([for (var i = 0; i < _parallel; i++) worker()]);

    final out = <Episode>[];
    var complete = true;
    for (var i = 0; i < seasons.length; i++) {
      final eps = lists[i];
      // AniList pages address an episode by its position in this list. A hole
      // would shift every later season and play the wrong episode, so stop at
      // the first season that could not be loaded; the next open retries.
      if (eps == null) {
        complete = false;
        break;
      }
      final first = i == 0;
      for (final e in eps) {
        out.add(_inSeason(e, seasons[i].number, keepId: first));
      }
    }
    if (out.isEmpty) return base;
    if (complete) {
      _cache.removeWhere(
        (_, v) => DateTime.now().difference(v.at) >= keepFor,
      );
      _cache[cacheKey] = (at: DateTime.now(), episodes: out);
    }
    return out;
  }

  /// Episode ids are built from the number alone ("ep-1.0"), so S2 E1 would
  /// share its watch progress with S1 E1. The first season keeps its ids, and
  /// with them the progress saved so far.
  static Episode _inSeason(Episode e, int season, {required bool keepId}) =>
      Episode(
        id: keepId ? e.id : 's$season-${e.id}',
        title: e.title,
        number: e.number,
        url: e.url,
        date: e.date,
        thumbnail: e.thumbnail,
        filler: e.filler,
        season: season,
        scanlator: e.scanlator,
        description: e.description,
      );

  static final RegExp _urlNumber = RegExp(
    r'(?:staffel|season|saison|temporada|stagione)[-_/=]?(\d{1,3})(?!\d)',
    caseSensitive: false,
  );
  static final RegExp _titleNumber = RegExp(
    r'\b(?:staffel|season|saison|temporada|stagione)\s*(\d{1,3})\s*$',
    caseSensitive: false,
  );
  static final RegExp _films = RegExp(
    r'\b(?:filme?|movies?|specials?|ovas?)\s*$',
    caseSensitive: false,
  );

  /// [refs] with their season numbers, in order. Films and specials (season 0)
  /// are left out: they would push every episode of season 1 back by one.
  /// When any season doesn't say its number, all are counted as listed.
  static List<({int number, String url})> numberedSeasons(
    List<AniyomiSeasonRef> refs,
  ) {
    final seen = <String>{};
    final found = <({int? number, String url})>[];
    for (final r in refs) {
      if (r.url.isEmpty || !seen.add(r.url)) continue;
      final m =
          _titleNumber.firstMatch(r.title.trim()) ??
          _urlNumber.firstMatch(r.url);
      final n = m == null ? null : int.tryParse(m.group(1)!);
      if (n == 0 || (n == null && _films.hasMatch(r.title))) continue;
      found.add((number: n, url: r.url));
    }
    final numbers = {for (final s in found) s.number};
    if (numbers.contains(null) || numbers.length != found.length) {
      return [
        for (var i = 0; i < found.length; i++)
          (number: i + 1, url: found[i].url),
      ];
    }
    return [for (final s in found) (number: s.number!, url: s.url)]
      ..sort((a, b) => a.number.compareTo(b.number));
  }
}
