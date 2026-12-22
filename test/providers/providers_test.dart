import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score/core/data/repositories/game_repository.dart';
import 'package:score/core/models/game.dart';
import 'package:score/core/models/game_played.dart';
import 'package:score/core/providers/app_providers.dart';

void main() {
  group('Providers', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer();
    });

    tearDown(() {
      container.dispose();
    });

    test('allGamesProvider returns 7 default games', () {
      final games = container.read(allGamesProvider);
      expect(games.length, 7);
    });

    test('allPlayersProvider starts empty', () {
      final players = container.read(allPlayersProvider);
      expect(players, isEmpty);
    });

    test('allGroupsProvider starts empty', () {
      final groups = container.read(allGroupsProvider);
      expect(groups, isEmpty);
    });

    test('activeGamesProvider starts empty', () {
      final active = container.read(activeGamesProvider);
      expect(active, isEmpty);
    });

    test('finishedGamesProvider starts empty', () {
      final finished = container.read(finishedGamesProvider);
      expect(finished, isEmpty);
    });

    test('selectedTabProvider defaults to all', () {
      final tab = container.read(selectedTabProvider);
      expect(tab, 'all');
    });

    test('themeModeProvider defaults to light', () {
      final theme = container.read(themeModeProvider);
      expect(theme, ThemeMode.light);
    });
  });

  group('applyRoundsRound', () {
    final mindup = defaultGames.firstWhere((g) => g.id == 'mindup');
    final skyjo = defaultGames.firstWhere((g) => g.id == 'skyjo');

    GamePlayed newSession(Game game) => GamePlayed(
          id: 'session',
          gameId: game.id,
          playerIds: const ['a', 'b', 'c'],
          scores: const {'a': 0, 'b': 0, 'c': 0},
        );

    test('MindUp accumulates rounds without a finisher and ends after 3 rounds', () {
      var played = newSession(mindup);

      var outcome = applyRoundsRound(mindup, played, {'a': 30, 'b': 20, 'c': 10}, null);
      expect(outcome.gameOver, false);
      expect(outcome.winnerId, isNull);
      expect(outcome.rounds.single.finisherId, isNull);
      played = played.copyWith(scores: outcome.totals, rounds: outcome.rounds);

      outcome = applyRoundsRound(mindup, played, {'a': 5, 'b': 40, 'c': 20}, null);
      expect(outcome.gameOver, false);
      played = played.copyWith(scores: outcome.totals, rounds: outcome.rounds);

      outcome = applyRoundsRound(mindup, played, {'a': 1, 'b': 1, 'c': 50}, null);
      expect(outcome.gameOver, true);
      expect(outcome.rounds.length, 3);
      expect(outcome.totals, {'a': 36, 'b': 61, 'c': 80});
      expect(outcome.winnerId, 'c');
    });

    test('MindUp never doubles a finisher', () {
      final played = newSession(mindup);
      final outcome = applyRoundsRound(mindup, played, {'a': 40, 'b': 10, 'c': 20}, 'a');
      expect(outcome.totals['a'], 40);
    });

    test('MindUp leaves the winner empty on a tie', () {
      var played = newSession(mindup).copyWith(rounds: const []);
      var outcome = applyRoundsRound(mindup, played, {'a': 10, 'b': 10, 'c': 10}, null);
      played = played.copyWith(scores: outcome.totals, rounds: outcome.rounds);
      outcome = applyRoundsRound(mindup, played, {'a': 10, 'b': 10, 'c': 10}, null);
      played = played.copyWith(scores: outcome.totals, rounds: outcome.rounds);
      outcome = applyRoundsRound(mindup, played, {'a': 10, 'b': 10, 'c': 10}, null);
      expect(outcome.gameOver, true);
      expect(outcome.winnerId, isNull);
    });

    test('Skyjo doubles the finisher when they are not the lowest and ends at 100', () {
      final played = newSession(skyjo).copyWith(scores: const {'a': 90, 'b': 85, 'c': 70});
      final outcome = applyRoundsRound(skyjo, played, {'a': 10, 'b': 5, 'c': 10}, 'a');
      expect(outcome.rounds.single.scores['a'], 20);
      expect(outcome.totals, {'a': 110, 'b': 90, 'c': 80});
      expect(outcome.gameOver, true);
      expect(outcome.winnerId, 'c');
    });

    test('Skyjo does not double a finisher who is the lowest', () {
      final played = newSession(skyjo).copyWith(scores: const {'a': 10, 'b': 10, 'c': 10});
      final outcome = applyRoundsRound(skyjo, played, {'a': 5, 'b': 10, 'c': 15}, 'a');
      expect(outcome.rounds.single.scores['a'], 5);
      expect(outcome.totals, {'a': 15, 'b': 20, 'c': 25});
      expect(outcome.gameOver, false);
      expect(outcome.winnerId, isNull);
    });
  });

  group('categoryTotal', () {
    final mindup = defaultGames.firstWhere((g) => g.id == 'mindup');

    test('multiplies each column by its Score card value and adds the bubbles', () {
      final total = categoryTotal(
        mindup.categories,
        const {
          'Colonne 1': 3,
          'Colonne 2': 1,
          'Colonne 4': 2,
          'Colonne 5': 4,
          'Bulles bonus/malus': -1,
        },
        const {
          'Colonne 1': 5,
          'Colonne 2': 2,
          'Colonne 3': 1,
          'Colonne 4': 4,
          'Colonne 5': 3,
        },
      );
      expect(total, 3 * 5 + 1 * 2 + 2 * 4 + 4 * 3 - 1);
      expect(total, 36);
    });

    test('categoryRoundTotals gives one total per player', () {
      final totals = categoryRoundTotals(
        mindup,
        const {
          'a': {
            'Colonne 1': 3,
            'Colonne 2': 1,
            'Colonne 4': 2,
            'Colonne 5': 4,
            'Bulles bonus/malus': -1,
          },
          'b': {
            'Colonne 2': 2,
            'Colonne 3': 2,
            'Bulles bonus/malus': 2,
          },
        },
        const {
          'a': {'Colonne 1': 5, 'Colonne 2': 2, 'Colonne 3': 1, 'Colonne 4': 4, 'Colonne 5': 3},
          'b': {'Colonne 1': 4, 'Colonne 2': 5, 'Colonne 3': 3, 'Colonne 4': 2, 'Colonne 5': 1},
        },
      );
      expect(totals, {'a': 36, 'b': 18});
    });

    test('three MindUp rounds accumulate into a winning total', () {
      final round = {'a': 36, 'b': 18};
      var played = GamePlayed(
        id: 'session',
        gameId: 'mindup',
        playerIds: const ['a', 'b'],
        scores: const {'a': 0, 'b': 0},
      );

      var outcome = applyRoundsRound(mindup, played, round, null);
      expect(outcome.gameOver, false);
      expect(outcome.totals, {'a': 36, 'b': 18});
      played = played.copyWith(scores: outcome.totals, rounds: outcome.rounds);

      outcome = applyRoundsRound(mindup, played, round, null);
      expect(outcome.gameOver, false);
      played = played.copyWith(scores: outcome.totals, rounds: outcome.rounds);

      outcome = applyRoundsRound(mindup, played, round, null);
      expect(outcome.gameOver, true);
      expect(outcome.totals, {'a': 108, 'b': 54});
      expect(outcome.winnerId, 'a');
    });
  });
}
