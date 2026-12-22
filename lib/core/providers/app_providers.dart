import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../models/game.dart';
import '../models/player.dart';
import '../models/group.dart';
import '../models/game_played.dart';
import '../data/repositories/game_repository.dart';
import '../data/repositories/player_repository.dart';
import '../data/repositories/group_repository.dart';
import '../data/repositories/game_played_repository.dart';

import '../services/persistence_service.dart';

const _uuid = Uuid();

final themeModeProvider = StateProvider<ThemeMode>((ref) => PersistenceService.loadThemeMode());
final hapticEnabledProvider = StateProvider<bool>((ref) => PersistenceService.loadHapticEnabled());
final updateChannelProvider = StateProvider<String>((ref) => PersistenceService.loadUpdateChannel());
final gameDataVersionProvider = StateProvider<int>((ref) => 0);

void bumpGameVersion(WidgetRef ref) {
  ref.read(gameDataVersionProvider.notifier).state++;
}

final gameRepositoryProvider = Provider<GameRepository>(
  (ref) => GameRepository(
    customGames: PersistenceService.loadCustomGames(),
    myGameIds: PersistenceService.loadMyGameIds(),
  ),
);
final playerRepositoryProvider = Provider<PlayerRepository>(
  (ref) => PlayerRepository(players: PersistenceService.loadPlayers()),
);
final groupRepositoryProvider = Provider<GroupRepository>(
  (ref) => GroupRepository(groups: PersistenceService.loadGroups()),
);
final gamePlayedRepositoryProvider = Provider<GamePlayedRepository>(
  (ref) => GamePlayedRepository(gamePlayed: PersistenceService.loadGamePlayed()),
);

final allGamesProvider = Provider<List<Game>>((ref) {
  ref.watch(gameDataVersionProvider);
  return ref.read(gameRepositoryProvider).all;
});

final myGamesProvider = Provider<List<Game>>((ref) {
  ref.watch(gameDataVersionProvider);
  return ref.read(gameRepositoryProvider).myGames;
});

final gameBankProvider = Provider<List<Game>>((ref) {
  ref.watch(gameDataVersionProvider);
  return ref.read(gameRepositoryProvider).bank;
});

final allPlayersProvider = Provider<List<Player>>((ref) {
  ref.watch(gameDataVersionProvider);
  return ref.read(playerRepositoryProvider).all;
});

final allGroupsProvider = Provider<List<Group>>((ref) {
  ref.watch(gameDataVersionProvider);
  return ref.read(groupRepositoryProvider).all;
});

final activeGamesProvider = Provider<List<GamePlayed>>((ref) {
  ref.watch(gameDataVersionProvider);
  return ref.read(gamePlayedRepositoryProvider).active;
});

final finishedGamesProvider = Provider<List<GamePlayed>>((ref) {
  ref.watch(gameDataVersionProvider);
  return ref.read(gamePlayedRepositoryProvider).finished;
});

final selectedTabProvider = StateProvider<String>((ref) => 'all');

final gamesByTabProvider = Provider<List<GamePlayed>>((ref) {
  final tab = ref.watch(selectedTabProvider);
  ref.watch(gameDataVersionProvider);
  final all = ref.read(gamePlayedRepositoryProvider).all;
  if (tab == 'all') return all;
  return all.where((g) => g.gameId == tab).toList();
});

void _saveData(WidgetRef ref) {
  final repo = ref.read(gameRepositoryProvider);
  PersistenceService.saveAll(
    customGames: repo.custom,
    players: ref.read(playerRepositoryProvider).all,
    groups: ref.read(groupRepositoryProvider).all,
    gamePlayed: ref.read(gamePlayedRepositoryProvider).all,
    myGameIds: repo.myGames.map((g) => g.id).toSet(),
  );
}

void addGame(WidgetRef ref, Game game) {
  ref.read(gameRepositoryProvider).addCustom(game);
  ref.invalidate(allGamesProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

void addPlayer(WidgetRef ref, Player player) {
  ref.read(playerRepositoryProvider).add(player);
  ref.invalidate(allPlayersProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

void updatePlayer(WidgetRef ref, String id, Player updated) {
  ref.read(playerRepositoryProvider).update(id, updated);
  ref.invalidate(allPlayersProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

void addGroup(WidgetRef ref, Group group) {
  ref.read(groupRepositoryProvider).add(group);
  ref.invalidate(allGroupsProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

String startGame(WidgetRef ref, String gameId, List<String> playerIds, {bool advancedScoring = false}) {
  final game = ref.read(gameRepositoryProvider).getById(gameId);
  final categoryScores = <String, Map<String, int>>{};
  final categoryMultipliers = <String, Map<String, int>>{};

  if (game != null && game.scoreType == ScoreType.categories) {
    for (final pid in playerIds) {
      categoryScores[pid] = {};
      categoryMultipliers[pid] = {};
      for (final cat in game.categories) {
        categoryScores[pid]![cat.label] = cat.defaultValue ?? 0;
        categoryMultipliers[pid]![cat.label] = cat.hasMultiplier ? 1 : 1;
      }
    }
  }

  final gamePlayed = GamePlayed(
    id: _uuid.v4(),
    gameId: gameId,
    status: GameStatus.inProgress,
    playerIds: playerIds,
    scores: {for (var id in playerIds) id: 0},
    categoryScores: categoryScores,
    categoryMultipliers: categoryMultipliers,
    advancedScoringEnabled: advancedScoring,
  );
  ref.read(gamePlayedRepositoryProvider).add(gamePlayed);
  ref.invalidate(activeGamesProvider);
  ref.invalidate(gamesByTabProvider);
  bumpGameVersion(ref);
  _saveData(ref);
  return gamePlayed.id;
}

void updateScore(WidgetRef ref, String gamePlayedId, String playerId, int delta) {
  final repo = ref.read(gamePlayedRepositoryProvider);
  final game = repo.getById(gamePlayedId);
  if (game == null) return;

  final newScores = Map<String, int>.from(game.scores);
  newScores[playerId] = (newScores[playerId] ?? 0) + delta;

  final entry = ScoreEntry(
    timestamp: DateTime.now(),
    scores: Map<String, int>.from(newScores),
  );

  repo.update(
    gamePlayedId,
    game.copyWith(
      scores: newScores,
      history: [...game.history, entry],
    ),
  );
  ref.invalidate(activeGamesProvider);
  ref.invalidate(gamesByTabProvider);
  bumpGameVersion(ref);
  _saveData(ref);

  final games = ref.read(allGamesProvider);
  final g = games.where((g) => g.id == game.gameId).firstOrNull;
  final endScore = g?.endScore;
  if (endScore != null && newScores.values.any((s) => s >= endScore)) {
    finishGame(ref, gamePlayedId);
  }
}

void finishGame(WidgetRef ref, String gamePlayedId) {
  final repo = ref.read(gamePlayedRepositoryProvider);
  final game = repo.getById(gamePlayedId);
  if (game == null) return;

  final finishTime = DateTime.now();

  String? winner;
  int highestScore = -1;
  game.scores.forEach((playerId, score) {
    if (score > highestScore) {
      highestScore = score;
      winner = playerId;
    } else if (score == highestScore) {
      winner = null;
    }
  });

  repo.update(
    gamePlayedId,
    game.copyWith(
      status: GameStatus.finished,
      duration: finishTime.difference(game.date),
      winnerId: winner,
    ),
  );
  ref.invalidate(activeGamesProvider);
  ref.invalidate(gamesByTabProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

class RoundsOutcome {
  final Map<String, int> totals;
  final List<RoundScore> rounds;
  final bool gameOver;
  final String? winnerId;

  const RoundsOutcome({
    required this.totals,
    required this.rounds,
    required this.gameOver,
    required this.winnerId,
  });
}

RoundsOutcome applyRoundsRound(
  Game? game,
  GamePlayed gamePlayed,
  Map<String, int> roundScores,
  String? finisherId,
) {
  final appliedScores = Map<String, int>.from(roundScores);
  final doublesFinisher = game?.doubleFinisherIfNotLowest ?? false;
  if (doublesFinisher &&
      finisherId != null &&
      finisherId.isNotEmpty &&
      appliedScores.isNotEmpty) {
    final lowest = appliedScores.values.reduce((a, b) => a < b ? a : b);
    final finisherScore = appliedScores[finisherId];
    if (finisherScore != null && finisherScore > lowest) {
      appliedScores[finisherId] = finisherScore * 2;
    }
  }

  final totals = Map<String, int>.from(gamePlayed.scores);
  for (final entry in appliedScores.entries) {
    totals[entry.key] = (totals[entry.key] ?? 0) + entry.value;
  }

  final rounds = [
    ...gamePlayed.rounds,
    RoundScore(
      date: DateTime.now(),
      scores: appliedScores,
      finisherId: finisherId,
    ),
  ];

  final endScore = game?.endScore;
  final roundsCount = game?.roundsCount;
  final reachedEndScore = endScore != null && totals.values.any((score) => score >= endScore);
  final reachedRoundsCount = roundsCount != null && rounds.length >= roundsCount;
  final gameOver = reachedEndScore || reachedRoundsCount;

  String? winnerId;
  if (gameOver && totals.isNotEmpty) {
    final lowerWins = game?.lowerScoreWins ?? false;
    final best = totals.values.reduce(
      (a, b) => lowerWins ? (a < b ? a : b) : (a > b ? a : b),
    );
    final winners = totals.entries.where((entry) => entry.value == best).toList();
    if (winners.length == 1) {
      winnerId = winners.first.key;
    }
  }

  return RoundsOutcome(
    totals: totals,
    rounds: rounds,
    gameOver: gameOver,
    winnerId: winnerId,
  );
}

bool validateRoundsRound(
  WidgetRef ref,
  String gamePlayedId,
  Map<String, int> roundScores,
  String? finisherId,
) {
  final repo = ref.read(gamePlayedRepositoryProvider);
  final gamePlayed = repo.getById(gamePlayedId);
  if (gamePlayed == null) return false;

  final game = ref.read(gameRepositoryProvider).getById(gamePlayed.gameId);
  final outcome = applyRoundsRound(game, gamePlayed, roundScores, finisherId);

  final history = [
    ...gamePlayed.history,
    ScoreEntry(
      timestamp: DateTime.now(),
      scores: Map<String, int>.from(outcome.totals),
    ),
  ];

  repo.update(
    gamePlayedId,
    gamePlayed.copyWith(
      scores: outcome.totals,
      rounds: outcome.rounds,
      history: history,
      status: outcome.gameOver ? GameStatus.finished : GameStatus.inProgress,
      winnerId: outcome.winnerId,
    ),
  );
  ref.invalidate(activeGamesProvider);
  ref.invalidate(finishedGamesProvider);
  ref.invalidate(gamesByTabProvider);
  bumpGameVersion(ref);
  _saveData(ref);
  return outcome.gameOver;
}

int categoryTotal(
  List<ScoringCategory> categories,
  Map<String, int> counts,
  Map<String, int> multipliers,
) {
  var total = 0;
  for (final category in categories) {
    final count = counts[category.label] ?? 0;
    final multiplier = multipliers[category.label] ?? 1;
    total += count * multiplier;
  }
  return total;
}

Map<String, int> categoryRoundTotals(
  Game game,
  Map<String, Map<String, int>> countsByPlayer,
  Map<String, Map<String, int>> multipliersByPlayer,
) {
  return {
    for (final entry in countsByPlayer.entries)
      entry.key: categoryTotal(
        game.categories,
        entry.value,
        multipliersByPlayer[entry.key] ?? const {},
      ),
  };
}

bool validateCategoryRound(
  WidgetRef ref,
  String gamePlayedId,
  Map<String, int> roundScores,
) {
  final repo = ref.read(gamePlayedRepositoryProvider);
  final gamePlayed = repo.getById(gamePlayedId);
  if (gamePlayed == null) return false;

  repo.update(
    gamePlayedId,
    gamePlayed.copyWith(
      categoryScores: const <String, Map<String, int>>{},
      categoryMultipliers: const <String, Map<String, int>>{},
    ),
  );
  return validateRoundsRound(ref, gamePlayedId, roundScores, null);
}

void removeHistoryEntry(WidgetRef ref, String gamePlayedId) {
  ref.read(gamePlayedRepositoryProvider).remove(gamePlayedId);
  ref.invalidate(gamesByTabProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

void deletePlayer(WidgetRef ref, String id) {
  ref.read(playerRepositoryProvider).remove(id);
  ref.invalidate(allPlayersProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

void deleteGame(WidgetRef ref, String id) {
  ref.read(gameRepositoryProvider).remove(id);
  ref.invalidate(allGamesProvider);
  ref.invalidate(gamesByTabProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

void deleteGroup(WidgetRef ref, String id) {
  ref.read(groupRepositoryProvider).remove(id);
  ref.invalidate(allGroupsProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

void addToMyGames(WidgetRef ref, String id) {
  ref.read(gameRepositoryProvider).addToMyGames(id);
  ref.invalidate(allGamesProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

void removeFromMyGames(WidgetRef ref, String id) {
  ref.read(gameRepositoryProvider).removeFromMyGames(id);
  ref.invalidate(allGamesProvider);
  bumpGameVersion(ref);
  _saveData(ref);
}

Future<void> saveTheme(WidgetRef ref, ThemeMode mode) async {
  await PersistenceService.saveThemeMode(mode);
}
