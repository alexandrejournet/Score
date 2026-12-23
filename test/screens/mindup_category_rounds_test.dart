import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score/core/data/repositories/game_played_repository.dart';
import 'package:score/core/data/repositories/player_repository.dart';
import 'package:score/core/l10n/app_localizations.dart';
import 'package:score/core/models/game_played.dart';
import 'package:score/core/models/player.dart';
import 'package:score/core/providers/app_providers.dart';
import 'package:score/features/game_session/category_game_screen.dart';

void main() {
  testWidgets('MindUp: 5 columns x multiplier, validating a round', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const players = [
      Player(id: 'a', name: 'Alice'),
      Player(id: 'b', name: 'Bob'),
      Player(id: 'c', name: 'Chloé'),
    ];
    final session = GamePlayed(
      id: 'session',
      gameId: 'mindup',
      playerIds: const ['a', 'b', 'c'],
      scores: const {'a': 0, 'b': 0, 'c': 0},
    );
    final gamePlayedRepo = GamePlayedRepository(gamePlayed: [session]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerRepositoryProvider.overrideWithValue(PlayerRepository(players: players)),
          gamePlayedRepositoryProvider.overrideWithValue(gamePlayedRepo),
        ],
        child: const MaterialApp(
          locale: Locale('fr'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: CategoryGameScreen(gamePlayedId: 'session'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Manche 1/3'), findsOneWidget);
    for (var column = 1; column <= 5; column++) {
      expect(find.text('Colonne $column'), findsOneWidget);
    }
    expect(find.text('Bulles bonus/malus'), findsOneWidget);
    expect(find.text('Valider la manche'), findsOneWidget);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(11));

    await tester.enterText(fields.at(0), '3');
    await tester.pump();
    await tester.enterText(fields.at(1), '5');
    await tester.pump();
    expect(find.text('15'), findsWidgets);

    await tester.enterText(fields.at(4), '2');
    await tester.pump();
    await tester.enterText(fields.at(5), '4');
    await tester.pump();
    await tester.enterText(fields.at(10), '-1');
    await tester.pump();
    expect(find.text('22'), findsWidgets);
    expect(find.textContaining('Manche'), findsOneWidget);

    await tester.tap(find.text('Bob'));
    await tester.pump();
    final bobFields = find.byType(TextField);
    expect(tester.widget<TextField>(bobFields.at(0)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(bobFields.at(1)).controller!.text, '5');
    expect(tester.widget<TextField>(bobFields.at(5)).controller!.text, '4');
    expect(tester.widget<TextField>(bobFields.at(10)).controller!.text, isEmpty);

    await tester.tap(find.text('Alice'));
    await tester.pump();

    await tester.tap(find.text('Valider la manche'));
    await tester.pump();

    final played = gamePlayedRepo.getById('session')!;
    expect(played.rounds.length, 1);
    expect(played.scores, {'a': 22, 'b': 0, 'c': 0});
    expect(played.categoryScores, isEmpty);
    expect(played.history.single.scores, {'a': 22, 'b': 0, 'c': 0});
    expect(find.text('Manche 2/3'), findsOneWidget);
    expect(find.text('22'), findsWidgets);
  });
}
