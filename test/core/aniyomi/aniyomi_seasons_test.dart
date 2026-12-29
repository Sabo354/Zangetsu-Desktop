import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/aniyomi/aniyomi_seasons.dart';
import 'package:watch_app/core/models/episode.dart';
import 'package:watch_app/core/repository/source_repository.dart';
import 'package:watch_app/features/detail/cubit/detail_cubit.dart';

List<Episode> _season(int s, int count) => [
  for (var i = 1; i <= count; i++)
    Episode(
      id: 'ep-$i.0',
      title: 'Staffel $s Folge $i : Titel',
      number: i.toDouble(),
      url: '/anime/x/staffel-$s/episode-$i',
    ),
];

// What the AniWorld extension lists for a show.
const _refs = <AniyomiSeasonRef>[
  (url: '/anime/x/staffel-0', title: 'X Filme'),
  (url: '/anime/x/staffel-1', title: 'X Staffel 1'),
  (url: '/anime/x/staffel-2', title: 'X Staffel 2'),
  (url: '/anime/x/staffel-3', title: 'X Staffel 3'),
];

int _seasonIn(String url) => int.parse(url.split('staffel-').last);

void main() {
  setUp(AniyomiSeasons.clearCache);

  test('every season arrives, in order, and the picker offers them', () async {
    final eps = await AniyomiSeasons.load(
      cacheKey: 'k',
      fetchEpisodes: (u) async => _season(u == null ? 1 : _seasonIn(u), 3),
      fetchSeasons: () async => _refs,
    );
    final shown = normalizeEpisodeOrder(eps);
    expect(shown.map((e) => (e.season, e.number)), [
      for (var s = 1; s <= 3; s++)
        for (var i = 1; i <= 3; i++) (s, i.toDouble()),
    ]);
    expect(seasonsOf(shown), {1, 2, 3});
    expect(episodesInSeason(shown, 2).length, 3);
    // Progress is keyed by id: unique, and unchanged for season 1.
    expect(shown.map((e) => e.id).toSet().length, 9);
    expect(shown.first.id, 'ep-1.0');
  });

  test('a source without seasons keeps its own list', () async {
    for (final seasons in [null, <AniyomiSeasonRef>[], _refs.sublist(1, 2)]) {
      final eps = await AniyomiSeasons.load(
        cacheKey: 'k',
        fetchEpisodes: (u) async => _season(1, 2),
        fetchSeasons: () async => seasons,
      );
      expect(eps, _season(1, 2));
    }
  });

  test('a season that fails never shifts the later ones', () async {
    var broken = true;
    Future<List<Episode>> load() => AniyomiSeasons.load(
      cacheKey: 'k',
      fetchEpisodes: (u) async {
        final s = u == null ? 1 : _seasonIn(u);
        return s == 2 && broken ? null : _season(s, 2);
      },
      fetchSeasons: () async => _refs,
    );
    expect(seasonsOf(await load()), {1});
    broken = false; // not remembered: the next open gets them all
    expect(seasonsOf(await load()), {1, 2, 3});
  });

  test('a finished list is reused instead of loaded again', () async {
    var calls = 0;
    for (var i = 0; i < 2; i++) {
      await AniyomiSeasons.load(
        cacheKey: 'k',
        fetchEpisodes: (u) async {
          calls++;
          return _season(u == null ? 1 : _seasonIn(u), 1);
        },
        fetchSeasons: () async => _refs,
      );
    }
    expect(calls, 4);
  });

  test('seasons without a number are counted as listed', () {
    expect(
      AniyomiSeasons.numberedSeasons(const [
        (url: '/a', title: 'Erster Teil'),
        (url: '/b', title: 'Zweiter Teil'),
      ]).map((s) => s.number),
      [1, 2],
    );
  });
}
