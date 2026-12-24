import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../api/chessbraining_api.dart';
import '../../api/match_socket_client.dart';
import '../../models/match_models.dart';
import '../../session/guest_session.dart';
import '../../services/sound_service.dart';
import 'fen.dart';

typedef MatchSocketFactory = MatchSocketClient Function({
  required String apiBaseUrl,
  required String matchId,
  required void Function(MatchModel match) onMatch,
  required void Function(bool connected) onConnectionChanged,
});

enum PowerupTargetMode {
  none,
  revivePawn,
}

enum PowerupEffectType {
  clockBoost,
  extraMove,
  revivePawn,
}

class BoardMoveAnimation {
  const BoardMoveAnimation({
    required this.id,
    required this.from,
    required this.to,
    required this.piece,
  });

  final int id;
  final String from;
  final String to;
  final String piece;
}

class PowerupEffect {
  const PowerupEffect({
    required this.id,
    required this.type,
    required this.playerName,
    required this.side,
  });

  final int id;
  final PowerupEffectType type;
  final String playerName;
  final String side;
}

class BrainRoundResultNotice {
  const BrainRoundResultNotice({
    required this.id,
    required this.roundId,
    required this.roundNumber,
    required this.whiteName,
    required this.blackName,
    required this.whiteScore,
    required this.blackScore,
    required this.winnerPlayerId,
    required this.winnerName,
    required this.awardedPoints,
  });

  final int id;
  final String roundId;
  final int roundNumber;
  final String whiteName;
  final String blackName;
  final int whiteScore;
  final int blackScore;
  final String? winnerPlayerId;
  final String winnerName;
  final int awardedPoints;

  bool get isTie => winnerPlayerId == null;
}

class MatchController extends ChangeNotifier {
  MatchController({
    required ChessbrainingApi api,
    required MatchSocketFactory socketFactory,
    required GuestSession guestSession,
  })  : _api = api,
        _socketFactory = socketFactory,
        playerId = guestSession.playerId,
        playerName = guestSession.playerName;

  ChessbrainingApi _api;
  Future<Map<String, dynamic>> sendPieceSwitch(
      {required bool arena,
      required String roundId,
      required bool ready,
      required List<Map<String, dynamic>> answers,
      required bool finished}) async {
    final id = arena ? brainMatch!.matchId : match!.matchId;
    final base =
        arena ? '/brain-matches/$id' : '/matches/$id/brain-rounds/current';
    final response = await _api
        .sendPieceSwitch('$base/piece-switch/${ready ? 'ready' : 'events'}', {
      'roundId': roundId,
      'playerId': playerId,
      'answers': answers,
      'finished': finished,
    });
    if (response['status'] == 'COMPLETED') {
      if (arena && brainMatch?.matchId == id) {
        _setBrainMatch(BrainMatchModel.fromJson(response));
      } else if (!arena && match?.matchId == id) {
        _setMatch(await _api.getMatch(id));
      }
    }
    return response;
  }

  final MatchSocketFactory _socketFactory;
  MatchSocketClient? _socket;

  String apiBaseUrl = ChessbrainingApi.defaultBaseUrl;
  final String playerId;
  String playerName;
  String botDifficulty = 'NORMAL';
  String botPreferredSide = 'WHITE';

  MatchModel? match;
  BrainMatchModel? brainMatch;
  GuestProfileModel? profile;
  BrainRoundModel? brainRound;
  List<LegalMoveModel> legalMoves = const [];
  String? selectedSquare;
  String? error;
  bool loading = false;
  bool profileLoading = false;
  bool brainRoundLoading = false;
  bool realtimeConnected = false;
  bool movePending = false;
  String brainMatchMode = 'RANDOM';
  BoardMoveAnimation? boardMoveAnimation;
  String? reviewFen;
  MoveModel? reviewMove;
  PowerupEffect? powerupEffect;
  BrainRoundResultNotice? brainRoundResultNotice;
  PowerupTargetMode powerupTargetMode = PowerupTargetMode.none;
  int _boardAnimationSequence = 0;
  int _powerupEffectSequence = 0;
  int _brainRoundResultSequence = 0;
  String? _lastBrainRoundResultRoundId;
  String? _loadingRematchMatchId;
  String? _loadingBrainRematchMatchId;
  Timer? _profileSaveDebounce;
  Timer? _brainMatchPoller;
  String? _brainPollingMatchId;

  PlayerModel? get me => match?.playerById(playerId);
  bool get isMyTurn => me != null && match?.sideToMove == me!.side;
  bool get isReviewingMove => reviewFen != null;
  String? get boardFen => reviewFen ?? match?.fen;
  MoveModel? get boardLastMove {
    if (reviewMove != null) {
      return reviewMove;
    }
    final moves = match?.moves;
    if (moves == null || moves.isEmpty) {
      return null;
    }
    return moves.last;
  }

  bool get canMove =>
      !isReviewingMove &&
      match?.isChessPhase == true &&
      isMyTurn &&
      !movePending;
  bool get canUseClockBoost {
    final current = match;
    final currentPlayer = me;
    return current != null &&
        current.isChessPhase &&
        !isReviewingMove &&
        currentPlayer != null &&
        currentPlayer.brainPoints >= 1;
  }

  bool get canArmExtraMove {
    final current = match;
    final currentPlayer = me;
    if (current == null ||
        !current.isChessPhase ||
        isReviewingMove ||
        currentPlayer == null ||
        !isMyTurn ||
        currentPlayer.brainPoints < 4 ||
        currentPlayer.extraMoveArmed ||
        currentPlayer.extraMoveActive) {
      return false;
    }
    final interval = current.brainRoundIntervalMoves * 2;
    return interval <= 0 || (current.plyCount + 1) % interval != 0;
  }

  bool get canRevivePawn {
    final current = match;
    final currentPlayer = me;
    return current != null &&
        current.isChessPhase &&
        !isReviewingMove &&
        currentPlayer != null &&
        isMyTurn &&
        currentPlayer.brainPoints >= 3 &&
        currentPlayer.revivablePawns > 0;
  }

  bool get isRevivePawnTargeting =>
      powerupTargetMode == PowerupTargetMode.revivePawn;

  int get nextBrainQuestionIndex {
    final round = brainRound;
    final currentPlayer = me;
    if (round == null || currentPlayer == null) {
      return 0;
    }
    return currentPlayer.side == 'WHITE'
        ? round.nextWhiteQuestionIndex
        : round.nextBlackQuestionIndex;
  }

  void updateApiBaseUrl(String value) {
    if (playerId.startsWith('acct_')) return;
    apiBaseUrl = value.trim();
    _api = _api.copyWithBaseUrl(apiBaseUrl);
    notifyListeners();
  }

  void updatePlayerName(String value) {
    playerName = value.trim().isEmpty ? 'Player' : value.trim();
    if (!playerId.startsWith('acct_')) unawaited(GuestSession.saveName(playerName));
    _profileSaveDebounce?.cancel();
    _profileSaveDebounce = Timer(const Duration(milliseconds: 650), () {
      unawaited(saveProfileName(playerName));
    });
    notifyListeners();
  }

  Future<void> loadProfile() async {
    if (profileLoading) {
      return;
    }
    profileLoading = true;
    notifyListeners();
    try {
      profile = await _api.getGuestProfile(playerId);
      if (profile != null && profile!.playerName.trim().isNotEmpty) {
        playerName = profile!.playerName;
        if (!playerId.startsWith('acct_')) unawaited(GuestSession.saveName(playerName));
      } else {
        profile = await _api.updateGuestProfile(
          playerId: playerId,
          playerName: playerName,
        );
      }
      error = null;
    } catch (_) {
      // Profile data enriches the home screen; match play should remain usable
      // when Render is waking up or offline.
    } finally {
      profileLoading = false;
      notifyListeners();
    }
  }

  Future<void> saveProfileName(String value) async {
    final name = value.trim().isEmpty ? 'Player' : value.trim();
    try {
      profile = await _api.updateGuestProfile(
        playerId: playerId,
        playerName: name,
      );
      notifyListeners();
    } catch (_) {
      // Local guest name is already saved, so keep play unblocked.
    }
  }

  void dismissPowerupEffect(int id) {
    if (powerupEffect?.id != id) {
      return;
    }
    powerupEffect = null;
    notifyListeners();
  }

  void dismissBrainRoundResult(int id) {
    if (brainRoundResultNotice?.id != id) {
      return;
    }
    brainRoundResultNotice = null;
    notifyListeners();
  }

  void viewMovePosition(MoveModel move) {
    reviewFen = move.fenAfter;
    reviewMove = move;
    selectedSquare = null;
    legalMoves = const [];
    powerupTargetMode = PowerupTargetMode.none;
    boardMoveAnimation = null;
    notifyListeners();
  }

  void returnToLivePosition() {
    if (!isReviewingMove) {
      return;
    }
    reviewFen = null;
    reviewMove = null;
    selectedSquare = null;
    notifyListeners();
    unawaited(_loadLegalMoves().then((_) => notifyListeners()));
  }

  Future<void> createMatch() {
    return _run(() async {
      _setMatch(await _api.createMatch(
        playerId: playerId,
        playerName: playerName,
      ));
      SoundService.instance.playNotify();
    });
  }

  Future<void> quickplay() {
    return _run(() async {
      _setMatch(await _api.quickplay(
        playerId: playerId,
        playerName: playerName,
      ));
      SoundService.instance.playNotify();
    });
  }

  void setBotDifficulty(String value) {
    botDifficulty = value;
    notifyListeners();
  }

  void setBotPreferredSide(String value) {
    botPreferredSide = value;
    notifyListeners();
  }

  Future<void> playBot() {
    return _run(() async {
      _setMatch(await _api.createBotMatch(
        playerId: playerId,
        playerName: playerName,
        difficulty: botDifficulty,
        preferredSide: botPreferredSide,
      ));
      SoundService.instance.playNotify();
    });
  }

  Future<void> joinMatch(String inviteCode) {
    return _run(() async {
      _setMatch(await _api.joinMatch(
        inviteCode: inviteCode,
        playerId: playerId,
        playerName: playerName,
      ));
      SoundService.instance.playNotify();
    });
  }

  void setBrainMatchMode(String value) {
    brainMatchMode = value;
    notifyListeners();
  }

  Future<void> createBrainMatch() {
    return _run(() async {
      _setBrainMatch(await _api.createBrainMatch(
        playerId: playerId,
        playerName: playerName,
        mode: brainMatchMode,
      ));
      SoundService.instance.playNotify();
    });
  }

  Future<void> joinBrainMatch(String inviteCode) {
    return _run(() async {
      _setBrainMatch(await _api.joinBrainMatch(
        inviteCode: inviteCode,
        playerId: playerId,
        playerName: playerName,
      ));
      SoundService.instance.playNotify();
    });
  }

  Future<void> refreshBrainMatch() {
    final current = brainMatch;
    if (current == null) {
      return Future.value();
    }
    return _run(() async {
      _setBrainMatch(await _api.getBrainMatch(current.matchId));
    });
  }

  Future<void> submitBrainArenaAnswers(Map<int, int> answers,
      {bool finalSubmission = true}) async {
    final current = brainMatch;
    if (current == null || !current.isActive) {
      return Future.value();
    }
    final result = await _api.submitBrainMatchAnswers(
      finalSubmission: finalSubmission,
      matchId: current.matchId,
      playerId: playerId,
      answers: answers,
    );
    if (finalSubmission) _setBrainMatch(result);
  }

  Future<void> submitBrainArenaPath({
    required int puzzleIndex,
    required List<List<int>> path,
  }) {
    final current = brainMatch;
    if (current == null || !current.isActive) {
      return Future.value();
    }
    return _run(() async {
      _setBrainMatch(await _api.submitBrainMatchPath(
        matchId: current.matchId,
        playerId: playerId,
        puzzleIndex: puzzleIndex,
        path: path,
      ));
    });
  }

  Future<void> submitBrainArenaMemoryTurn({
    required int firstIndex,
    required int secondIndex,
  }) {
    final current = brainMatch;
    if (current == null || !current.isActive) {
      return Future.value();
    }
    return _run(() async {
      _setBrainMatch(await _api.submitBrainMatchMemoryTurn(
        matchId: current.matchId,
        playerId: playerId,
        firstIndex: firstIndex,
        secondIndex: secondIndex,
      ));
    });
  }

  Future<void> completeBrainArena() {
    final current = brainMatch;
    if (current == null || !current.isActive) {
      return Future.value();
    }
    return _run(() async {
      _setBrainMatch(await _api.completeBrainMatch(matchId: current.matchId));
    });
  }

  Future<void> requestBrainArenaRematch() {
    final current = brainMatch;
    if (current == null || !current.isCompleted) {
      return Future.value();
    }
    return _run(() async {
      _setBrainMatch(await _api.requestBrainMatchRematch(
        matchId: current.matchId,
        playerId: playerId,
      ));
    });
  }

  void leaveBrainArena() {
    brainMatch = null;
    _disconnectBrainPolling();
    notifyListeners();
  }

  Future<void> refresh() {
    final current = match;
    if (current == null) {
      return Future.value();
    }
    return _run(() async {
      _setMatch(await _api.getMatch(current.matchId));
    });
  }

  Future<void> selectSquare(String square) async {
    if (isReviewingMove) {
      returnToLivePosition();
      return;
    }
    if (powerupTargetMode == PowerupTargetMode.revivePawn) {
      await applyRevivePawn(square);
      return;
    }
    if (!canMove) {
      return;
    }
    final currentSelection = selectedSquare;
    if (currentSelection == null) {
      selectedSquare = square;
      notifyListeners();
      return;
    }

    final move = legalMoves.where((item) {
      return item.from == currentSelection && item.to == square;
    }).firstOrNull;

    if (move == null) {
      selectedSquare = square;
      notifyListeners();
      return;
    }

    final current = match!;
    final previousMatch = current;
    final previousLegalMoves = legalMoves;
    final piece = parseFenBoard(current.fen)[move.from];
    if (piece == null) {
      selectedSquare = square;
      notifyListeners();
      return;
    }

    final optimisticFen = applyMoveToFen(
      fen: current.fen,
      from: move.from,
      to: move.to,
      promotion: move.promotion,
    );
    final optimisticMove = MoveModel(
      plyNumber: current.plyCount + 1,
      playerId: playerId,
      side: current.sideToMove,
      from: move.from,
      to: move.to,
      promotion: move.promotion,
      fenBefore: current.fen,
      fenAfter: optimisticFen,
    );

    match = current.copyWith(
      fen: optimisticFen,
      sideToMove: _oppositeSide(current.sideToMove),
      plyCount: current.plyCount + 1,
      moves: List.unmodifiable([...current.moves, optimisticMove]),
    );
    selectedSquare = null;
    legalMoves = const [];
    movePending = true;
    error = null;
    boardMoveAnimation = BoardMoveAnimation(
      id: ++_boardAnimationSequence,
      from: move.from,
      to: move.to,
      piece: piece,
    );
    notifyListeners();
    unawaited(SoundService.instance.playMove());

    try {
      final confirmed = await _api.submitMove(
        matchId: current.matchId,
        playerId: playerId,
        from: move.from,
        to: move.to,
        promotion: move.promotion,
      );
      movePending = false;
      _setMatch(confirmed);
    } on ApiException catch (exception) {
      match = previousMatch;
      legalMoves = previousLegalMoves;
      movePending = false;
      boardMoveAnimation = null;
      error = _friendlyError(exception);
      SoundService.instance.playError();
      notifyListeners();
    } catch (exception) {
      match = previousMatch;
      legalMoves = previousLegalMoves;
      movePending = false;
      boardMoveAnimation = null;
      error = _friendlyError(exception);
      SoundService.instance.playError();
      notifyListeners();
    }
  }

  Future<void> loadCurrentBrainRound() async {
    final current = match;
    if (current == null || !current.isBrainRound) {
      brainRound = null;
      return;
    }
    brainRoundLoading = true;
    notifyListeners();
    try {
      final round = await _api.getCurrentBrainRound(current.matchId);
      if (match?.matchId != current.matchId || match?.isBrainRound != true) {
        return;
      }
      brainRound = round;
      if (round.isCompleted) {
        _setMatch(await _api.getMatch(current.matchId));
      }
    } on ApiException catch (exception) {
      if (exception.code == 'BRAIN_ROUND_NOT_FOUND' ||
          exception.code == 'NOT_IN_BRAIN_ROUND') {
        final latest = await _api.getMatch(current.matchId);
        if (!latest.isBrainRound) {
          brainRound = null;
          _setMatch(latest);
          return;
        }
      }
      error = _friendlyError(exception);
      SoundService.instance.playError();
      unawaited(_recoverFromBrainRoundLoadFailure());
    } catch (exception) {
      error = _friendlyError(exception);
      SoundService.instance.playError();
      unawaited(_recoverFromBrainRoundLoadFailure());
    } finally {
      brainRoundLoading = false;
      notifyListeners();
    }
  }

  Future<void> _recoverFromBrainRoundLoadFailure() async {
    final current = match;
    if (current == null || !current.isBrainRound) {
      return;
    }
    // The match is stuck in a brain round but its data could not be loaded.
    // Avoid a permanently blocked board by letting the server finish the round
    // (or expire it) and returning to the chess phase so play can continue.
    try {
      await _api.completeBrainRound(matchId: current.matchId);
    } catch (_) {
      // Server will expire the round on its own if completion is rejected.
    }
    final latest = await _api.getMatch(current.matchId);
    if (!latest.isBrainRound) {
      brainRound = null;
    }
    _setMatch(latest);
  }

  Future<AnswerResultModel?> submitBrainRoundAnswer({
    required int questionIndex,
    required int answer,
  }) async {
    final current = match;
    if (current == null) {
      return null;
    }
    try {
      final result = await _api.submitBrainRoundAnswer(
        matchId: current.matchId,
        playerId: playerId,
        questionIndex: questionIndex,
        answer: answer,
      );
      final currentRound = brainRound;
      if (currentRound != null) {
        final isWhite = me?.side == 'WHITE';
        final nextWhite = isWhite
            ? min(currentRound.nextWhiteQuestionIndex + 1,
                currentRound.totalQuestions)
            : currentRound.nextWhiteQuestionIndex;
        final nextBlack = isWhite
            ? currentRound.nextBlackQuestionIndex
            : min(currentRound.nextBlackQuestionIndex + 1,
                currentRound.totalQuestions);
        brainRound = BrainRoundModel(
          roundId: currentRound.roundId,
          roundNumber: currentRound.roundNumber,
          status: currentRound.status,
          puzzleType: currentRound.puzzleType,
          puzzles: currentRound.puzzles,
          totalQuestions: currentRound.totalQuestions,
          whiteCorrectCount: isWhite
              ? result.playerCorrectCount
              : currentRound.whiteCorrectCount,
          blackCorrectCount: isWhite
              ? currentRound.blackCorrectCount
              : result.playerCorrectCount,
          nextWhiteQuestionIndex: nextWhite,
          nextBlackQuestionIndex: nextBlack,
          winnerPlayerId: currentRound.winnerPlayerId,
          startedAt: currentRound.startedAt,
          expiresAt: currentRound.expiresAt,
          completedAt: currentRound.completedAt,
        );
      }
      notifyListeners();
      return result;
    } on ApiException catch (exception) {
      error = _friendlyError(exception);
      SoundService.instance.playError();
    } catch (exception) {
      error = _friendlyError(exception);
      SoundService.instance.playError();
    }
    notifyListeners();
    return null;
  }

  Future<BrainRoundSubmissionModel?> submitBrainRoundAnswers(
      Map<int, int> answers,
      {bool finalSubmission = true}) async {
    final current = match;
    if (current == null) {
      return null;
    }
    try {
      final result = await _api.submitBrainRoundAnswers(
        finalSubmission: finalSubmission,
        matchId: current.matchId,
        playerId: playerId,
        answers: answers,
      );
      final currentRound = brainRound;
      if (currentRound != null) {
        final isWhite = me?.side == 'WHITE';
        brainRound = BrainRoundModel(
          solutions: currentRound.solutions,
          roundId: currentRound.roundId,
          roundNumber: currentRound.roundNumber,
          status: currentRound.status,
          puzzleType: currentRound.puzzleType,
          puzzles: currentRound.puzzles,
          totalQuestions: currentRound.totalQuestions,
          whiteCorrectCount: isWhite
              ? result.playerCorrectCount
              : currentRound.whiteCorrectCount,
          blackCorrectCount: isWhite
              ? currentRound.blackCorrectCount
              : result.playerCorrectCount,
          nextWhiteQuestionIndex: isWhite
              ? result.playerAnsweredCount
              : currentRound.nextWhiteQuestionIndex,
          nextBlackQuestionIndex: isWhite
              ? currentRound.nextBlackQuestionIndex
              : result.playerAnsweredCount,
          winnerPlayerId: currentRound.winnerPlayerId,
          startedAt: currentRound.startedAt,
          expiresAt: currentRound.expiresAt,
          completedAt: currentRound.completedAt,
        );
      }
      if (result.roundCompleted) {
        _setMatch(await _api.getMatch(current.matchId));
      } else {
        notifyListeners();
      }
      return result;
    } on ApiException catch (exception) {
      if (exception.code == 'BRAIN_ROUND_NOT_FOUND' ||
          exception.code == 'NOT_IN_BRAIN_ROUND') {
        final latest = await _api.getMatch(current.matchId);
        if (!latest.isBrainRound) {
          brainRound = null;
          _setMatch(latest);
          return null;
        }
      }
      error = _friendlyError(exception);
      SoundService.instance.playError();
    } catch (exception) {
      error = _friendlyError(exception);
      SoundService.instance.playError();
    }
    notifyListeners();
    return null;
  }

  Future<void> completeBrainRound() {
    final current = match;
    if (current == null) {
      return Future.value();
    }
    return _run(() async {
      await _api.completeBrainRound(matchId: current.matchId);
      _setMatch(await _api.getMatch(current.matchId));
    });
  }

  Future<AnswerResultModel?> submitDotConnectPath({
    required int puzzleIndex,
    required List<List<int>> path,
  }) async {
    final current = match;
    if (current == null) {
      return null;
    }
    try {
      final result = await _api.submitDotConnectPath(
        matchId: current.matchId,
        playerId: playerId,
        puzzleIndex: puzzleIndex,
        path: path,
      );
      final currentRound = brainRound;
      if (currentRound != null) {
        final isWhite = me?.side == 'WHITE';
        final nextWhite = isWhite
            ? min(currentRound.nextWhiteQuestionIndex + 1,
                currentRound.totalQuestions)
            : currentRound.nextWhiteQuestionIndex;
        final nextBlack = isWhite
            ? currentRound.nextBlackQuestionIndex
            : min(currentRound.nextBlackQuestionIndex + 1,
                currentRound.totalQuestions);
        brainRound = BrainRoundModel(
          roundId: currentRound.roundId,
          roundNumber: currentRound.roundNumber,
          status: currentRound.status,
          puzzleType: currentRound.puzzleType,
          puzzles: currentRound.puzzles,
          totalQuestions: currentRound.totalQuestions,
          whiteCorrectCount: isWhite
              ? result.playerCorrectCount
              : currentRound.whiteCorrectCount,
          blackCorrectCount: isWhite
              ? currentRound.blackCorrectCount
              : result.playerCorrectCount,
          nextWhiteQuestionIndex: nextWhite,
          nextBlackQuestionIndex: nextBlack,
          winnerPlayerId: currentRound.winnerPlayerId,
          startedAt: currentRound.startedAt,
          expiresAt: currentRound.expiresAt,
          completedAt: currentRound.completedAt,
        );
      }
      notifyListeners();
      return result;
    } on ApiException catch (exception) {
      error = exception.message;
      SoundService.instance.playError();
    } catch (exception) {
      error = exception.toString();
      SoundService.instance.playError();
    }
    notifyListeners();
    return null;
  }

  Future<BrainRoundModel?> submitMemoryTurn({
    required int firstIndex,
    required int secondIndex,
  }) async {
    final current = match;
    if (current == null) {
      return null;
    }
    try {
      final result = await _api.submitMemoryTurn(
        matchId: current.matchId,
        playerId: playerId,
        firstIndex: firstIndex,
        secondIndex: secondIndex,
      );
      brainRound = result;
      if (result.isCompleted) {
        _setMatch(await _api.getMatch(current.matchId));
      } else {
        await refresh();
      }
      notifyListeners();
      return result;
    } on ApiException catch (exception) {
      error = exception.message;
      SoundService.instance.playError();
    } catch (exception) {
      error = exception.toString();
      SoundService.instance.playError();
    }
    notifyListeners();
    return null;
  }

  Future<void> resign() {
    final current = match;
    if (current == null) {
      return Future.value();
    }
    return _run(() async {
      _setMatch(await _api.resign(
        matchId: current.matchId,
        playerId: playerId,
      ));
    });
  }

  Future<void> requestRematch() {
    final current = match;
    if (current == null || !current.isCompleted) {
      return Future.value();
    }
    return _run(() async {
      _setMatch(await _api.requestRematch(
        matchId: current.matchId,
        playerId: playerId,
      ));
    });
  }

  Future<void> applyClockBoost() {
    final current = match;
    if (current == null || !canUseClockBoost) {
      return Future.value();
    }
    return _run(() async {
      _setMatch(await _api.applyPowerup(
        matchId: current.matchId,
        playerId: playerId,
        type: 'CLOCK_BOOST_30',
      ));
    });
  }

  Future<void> armExtraMove() {
    final current = match;
    if (current == null || !canArmExtraMove) {
      return Future.value();
    }
    return _run(() async {
      _setMatch(await _api.applyPowerup(
        matchId: current.matchId,
        playerId: playerId,
        type: 'EXTRA_MOVE',
      ));
    });
  }

  void startRevivePawnTargeting() {
    if (!canRevivePawn) {
      return;
    }
    powerupTargetMode = PowerupTargetMode.revivePawn;
    selectedSquare = null;
    error = null;
    notifyListeners();
  }

  void cancelPowerupTargeting() {
    powerupTargetMode = PowerupTargetMode.none;
    notifyListeners();
  }

  Future<void> applyRevivePawn(String targetSquare) {
    final current = match;
    if (current == null || !canRevivePawn) {
      return Future.value();
    }
    if (!isPowerupTarget(targetSquare)) {
      error = 'Choose an empty square between ranks 2 and 7.';
      SoundService.instance.playError();
      notifyListeners();
      return Future.value();
    }
    return _run(() async {
      _setMatch(await _api.applyPowerup(
        matchId: current.matchId,
        playerId: playerId,
        type: 'REVIVE_PAWN',
        targetSquare: targetSquare,
      ));
      powerupTargetMode = PowerupTargetMode.none;
    });
  }

  bool isLegalTarget(String square) {
    final source = selectedSquare;
    if (source == null) {
      return false;
    }
    return legalMoves.any((move) => move.from == source && move.to == square);
  }

  bool isPowerupTarget(String square) {
    if (isReviewingMove || !isRevivePawnTargeting || _pieceAt(square) != null) {
      return false;
    }
    final rank = int.tryParse(square.substring(1));
    return rank != 1 && rank != 8;
  }

  Future<void> _loadLegalMoves() async {
    final current = match;
    if (current == null || !canMove) {
      legalMoves = const [];
      return;
    }
    try {
      legalMoves = await _api.legalMoves(
        matchId: current.matchId,
        playerId: playerId,
      );
    } on ApiException catch (exception) {
      legalMoves = const [];
      error = _friendlyError(exception);
      SoundService.instance.playError();
    } catch (exception) {
      legalMoves = const [];
      error = _friendlyError(exception);
      SoundService.instance.playError();
    }
  }

  void _setMatch(MatchModel value) {
    final currentMatch = match;
    if (currentMatch != null && _isStaleMatchSnapshot(currentMatch, value)) {
      return;
    }

    final previousMatch = match;
    final previousMatchId = previousMatch?.matchId;
    final previousPlyCount = previousMatch?.plyCount ?? 0;
    final previousIsBrainRound = previousMatch?.isBrainRound ?? false;
    final previousIsCompleted = previousMatch?.isCompleted ?? false;

    final shouldClearReview = isReviewingMove &&
        (previousMatchId != value.matchId ||
            previousMatch?.plyCount != value.plyCount ||
            previousMatch?.fen != value.fen ||
            previousMatch?.phase != value.phase);

    match = value;
    if (shouldClearReview) {
      reviewFen = null;
      reviewMove = null;
    }
    selectedSquare = null;
    powerupTargetMode = PowerupTargetMode.none;
    movePending = false;
    if (!value.isBrainRound) {
      brainRound = null;
    }
    _connectRealtimeIfNeeded(previousMatchId);
    _loadAcceptedRematchIfNeeded(value);

    final plyIncreased = value.plyCount > previousPlyCount;
    final moveForAnimation = _animationForServerMove(previousMatch, value);
    if (moveForAnimation != null) {
      boardMoveAnimation = moveForAnimation;
    }
    final powerupForAnimation = _powerupEffectForMatchChange(
      previousMatch,
      value,
    );
    if (powerupForAnimation != null) {
      _showPowerupEffect(powerupForAnimation);
    }
    final matchJustStarted = previousMatch == null && value.isChessPhase;
    final matchJustCompleted = !previousIsCompleted && value.isCompleted;
    final brainRoundJustStarted = !previousIsBrainRound && value.isBrainRound;
    final brainRoundJustEnded = previousIsBrainRound && !value.isBrainRound;

    if (matchJustStarted) {
      SoundService.instance.playMatchStart();
      unawaited(SoundService.instance.startMusic());
    } else if (matchJustCompleted) {
      unawaited(SoundService.instance.stopMusic());
      final me = value.playerById(playerId);
      if (me != null) {
        if (value.winnerPlayerId == playerId) {
          SoundService.instance.playMatchEndWin();
        } else if (value.isDraw) {
          SoundService.instance.playMatchEndDraw();
        } else {
          SoundService.instance.playMatchEndLoss();
        }
      }
      unawaited(loadProfile());
    } else if (brainRoundJustStarted) {
      unawaited(SoundService.instance.stopMusic());
      SoundService.instance.playBrainRoundStart();
    } else if (brainRoundJustEnded) {
      SoundService.instance.playBrainRoundEnd();
      unawaited(SoundService.instance.startMusic());
    } else if (plyIncreased && value.isChessPhase) {
      SoundService.instance.playMove();
    }

    if (brainRoundJustEnded && value.latestBrainRoundResult != null) {
      _showBrainRoundResultFromMatch(value.latestBrainRoundResult!, value);
    } else if (brainRoundJustEnded) {
      unawaited(_loadLatestBrainRoundResult(value));
    }

    if (value.isBrainRound) {
      notifyListeners();
      unawaited(loadCurrentBrainRound());
    } else {
      notifyListeners();
      unawaited(_loadLegalMoves().then((_) => notifyListeners()));
    }
  }

  bool _isStaleMatchSnapshot(MatchModel current, MatchModel incoming) {
    if (incoming.matchId != current.matchId) {
      return false;
    }
    if (incoming.plyCount < current.plyCount) {
      return true;
    }
    if (incoming.plyCount == current.plyCount &&
        incoming.brainRoundCount < current.brainRoundCount) {
      return true;
    }
    if (current.isCompleted && !incoming.isCompleted) {
      return true;
    }
    if (current.latestBrainRoundResult != null &&
        incoming.isBrainRound &&
        !current.isBrainRound &&
        incoming.brainRoundCount <=
            current.latestBrainRoundResult!.roundNumber) {
      return true;
    }
    return false;
  }

  void _connectRealtimeIfNeeded(String? previousMatchId) {
    final current = match;
    if (current == null || previousMatchId == current.matchId) {
      return;
    }
    _socket?.disconnect();
    _socket = _socketFactory(
      apiBaseUrl: apiBaseUrl,
      matchId: current.matchId,
      onMatch: (value) {
        _setMatch(value);
      },
      onConnectionChanged: (value) {
        realtimeConnected = value;
        if (value) {
          refresh();
        }
        notifyListeners();
      },
    )..connect();
  }

  void _loadAcceptedRematchIfNeeded(MatchModel value) {
    final rematchMatchId = value.rematchMatchId;
    if (!value.isCompleted ||
        rematchMatchId == null ||
        rematchMatchId.isEmpty ||
        _loadingRematchMatchId == rematchMatchId) {
      return;
    }
    _loadingRematchMatchId = rematchMatchId;
    unawaited(_api.getMatch(rematchMatchId).then((rematch) {
      _loadingRematchMatchId = null;
      _setMatch(rematch);
    }).catchError((Object exception) {
      _loadingRematchMatchId = null;
      error = _friendlyError(exception);
      SoundService.instance.playError();
      notifyListeners();
    }));
  }

  void _setBrainMatch(BrainMatchModel value) {
    final previous = brainMatch;
    brainMatch = value;
    _connectBrainPollingIfNeeded(value);
    _loadAcceptedBrainRematchIfNeeded(value);

    final justStarted = previous?.isActive != true && value.isActive;
    final justCompleted = previous?.isCompleted != true && value.isCompleted;
    if (justStarted) {
      SoundService.instance.playBrainRoundStart();
    } else if (justCompleted) {
      SoundService.instance.playBrainRoundEnd();
    }
    notifyListeners();
  }

  void _connectBrainPollingIfNeeded(BrainMatchModel value) {
    if (_brainPollingMatchId == value.matchId) {
      return;
    }
    _disconnectBrainPolling();
    _brainPollingMatchId = value.matchId;
    _brainMatchPoller = Timer.periodic(const Duration(seconds: 2), (_) {
      final current = brainMatch;
      if (current == null || current.matchId != _brainPollingMatchId) {
        _disconnectBrainPolling();
        return;
      }
      unawaited(_api.getBrainMatch(current.matchId).then((latest) {
        if (brainMatch?.matchId == latest.matchId) {
          _setBrainMatch(latest);
        }
      }).catchError((Object exception) {
        // Polling is only for realtime feel. User-triggered actions still
        // surface errors through the normal loading path.
      }));
    });
  }

  void _disconnectBrainPolling() {
    _brainMatchPoller?.cancel();
    _brainMatchPoller = null;
    _brainPollingMatchId = null;
  }

  void _loadAcceptedBrainRematchIfNeeded(BrainMatchModel value) {
    final rematchMatchId = value.rematchMatchId;
    if (!value.isCompleted ||
        rematchMatchId == null ||
        rematchMatchId.isEmpty ||
        _loadingBrainRematchMatchId == rematchMatchId) {
      return;
    }
    _loadingBrainRematchMatchId = rematchMatchId;
    unawaited(_api.getBrainMatch(rematchMatchId).then((rematch) {
      _loadingBrainRematchMatchId = null;
      _setBrainMatch(rematch);
    }).catchError((Object exception) {
      _loadingBrainRematchMatchId = null;
      error = _friendlyError(exception);
      SoundService.instance.playError();
      notifyListeners();
    }));
  }

  BoardMoveAnimation? _animationForServerMove(
    MatchModel? previous,
    MatchModel next,
  ) {
    if (previous == null || next.plyCount <= previous.plyCount) {
      return null;
    }
    if (next.moves.isEmpty) {
      return null;
    }
    final move = next.moves.last;
    final piece = parseFenBoard(previous.fen)[move.from] ??
        parseFenBoard(next.fen)[move.to];
    if (piece == null) {
      return null;
    }
    return BoardMoveAnimation(
      id: ++_boardAnimationSequence,
      from: move.from,
      to: move.to,
      piece: piece,
    );
  }

  PowerupEffect? _powerupEffectForMatchChange(
    MatchModel? previous,
    MatchModel next,
  ) {
    if (previous == null || previous.matchId != next.matchId) {
      return null;
    }
    return _powerupEffectForPlayerChange(
          previousPlayer: previous.white,
          nextPlayer: next.white,
          previousMatch: previous,
          nextMatch: next,
        ) ??
        (previous.black == null || next.black == null
            ? null
            : _powerupEffectForPlayerChange(
                previousPlayer: previous.black!,
                nextPlayer: next.black!,
                previousMatch: previous,
                nextMatch: next,
              ));
  }

  PowerupEffect? _powerupEffectForPlayerChange({
    required PlayerModel previousPlayer,
    required PlayerModel nextPlayer,
    required MatchModel previousMatch,
    required MatchModel nextMatch,
  }) {
    final brainPointSpend = previousPlayer.brainPoints - nextPlayer.brainPoints;
    if (brainPointSpend <= 0) {
      return null;
    }

    final type = switch (brainPointSpend) {
      1 when nextPlayer.clockMs > previousPlayer.clockMs =>
        PowerupEffectType.clockBoost,
      4 when !previousPlayer.extraMoveArmed && nextPlayer.extraMoveArmed =>
        PowerupEffectType.extraMove,
      3
          when nextMatch.fen != previousMatch.fen &&
              nextMatch.moves.length == previousMatch.moves.length =>
        PowerupEffectType.revivePawn,
      _ => null,
    };
    if (type == null) {
      return null;
    }

    return PowerupEffect(
      id: _powerupEffectSequence + 1,
      type: type,
      playerName: nextPlayer.playerName,
      side: nextPlayer.side,
    );
  }

  void _showPowerupEffect(PowerupEffect effect) {
    powerupEffect = PowerupEffect(
      id: ++_powerupEffectSequence,
      type: effect.type,
      playerName: effect.playerName,
      side: effect.side,
    );
    SoundService.instance.playPowerup();
  }

  void _showBrainRoundResultFromMatch(
    BrainRoundResultModel result,
    MatchModel currentMatch,
  ) {
    if (_lastBrainRoundResultRoundId == result.roundId) {
      return;
    }

    final winner = result.winnerPlayerId == null
        ? null
        : currentMatch.playerById(result.winnerPlayerId!);
    brainRoundResultNotice = BrainRoundResultNotice(
      id: ++_brainRoundResultSequence,
      roundId: result.roundId,
      roundNumber: result.roundNumber,
      whiteName: currentMatch.white.playerName,
      blackName: currentMatch.black?.playerName ?? 'Black',
      whiteScore: result.whiteCorrectCount,
      blackScore: result.blackCorrectCount,
      winnerPlayerId: result.winnerPlayerId,
      winnerName: result.isTie ? 'Draw' : winner?.playerName ?? 'Winner',
      awardedPoints: result.awardedBrainPoints,
    );
    _lastBrainRoundResultRoundId = result.roundId;
  }

  Future<void> _loadLatestBrainRoundResult(MatchModel currentMatch) async {
    try {
      final result = await _api.getLatestBrainRoundResult(currentMatch.matchId);
      final notice = BrainRoundResultModel(
        roundId: result.roundId,
        roundNumber: result.roundNumber,
        whiteCorrectCount: result.whiteCorrectCount,
        blackCorrectCount: result.blackCorrectCount,
        winnerPlayerId: result.winnerPlayerId,
        awardedBrainPoints: result.winnerPlayerId == null ? 1 : 2,
        completedAt: result.completedAt ?? DateTime.now().toUtc(),
      );
      _showBrainRoundResultFromMatch(notice, currentMatch);
      notifyListeners();
    } catch (_) {
      // The match snapshot usually carries latestBrainRoundResult. This fetch
      // only hardens edge cases around websocket/order timing.
    }
  }

  String _oppositeSide(String side) => side == 'WHITE' ? 'BLACK' : 'WHITE';

  Future<void> _run(Future<void> Function() action) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } on ApiException catch (exception) {
      error = _friendlyError(exception);
      SoundService.instance.playError();
    } catch (exception) {
      error = _friendlyError(exception);
      SoundService.instance.playError();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  String? _pieceAt(String square) {
    final current = match;
    if (current == null) {
      return null;
    }
    final placement = current.fen.split(' ').first;
    final ranks = placement.split('/');
    for (var rankIndex = 0; rankIndex < ranks.length; rankIndex++) {
      final rank = 8 - rankIndex;
      var fileIndex = 0;
      for (final unit in ranks[rankIndex].split('')) {
        final emptyCount = int.tryParse(unit);
        if (emptyCount != null) {
          fileIndex += emptyCount;
          continue;
        }
        final file = String.fromCharCode('a'.codeUnitAt(0) + fileIndex);
        if ('$file$rank' == square) {
          return unit;
        }
        fileIndex++;
      }
    }
    return null;
  }

  String _friendlyError(Object exception) {
    if (exception is ApiException) {
      return switch (exception.code) {
        'REQUEST_TIMEOUT' =>
          'Could not reach the match server. Render may be waking up, so try again in a few seconds.',
        'MATCH_NOT_FOUND' =>
          'That match could not be found. Check the invite code and try again.',
        'CANNOT_JOIN_OWN_MATCH' =>
          'Open this invite on a second device or share it with a friend.',
        'MATCH_ALREADY_STARTED' =>
          'That table already has two players. Create a new private match instead.',
        'BRAIN_MATCH_NOT_FOUND' =>
          'That brain match could not be found. Check the code and try again.',
        'BRAIN_MATCH_FULL' =>
          'That brain match already has two players. Create a new one instead.',
        'BRAIN_MATCH_COMPLETED' =>
          'That brain match has already finished. Create a rematch instead.',
        'INVITE_CODE_REQUIRED' =>
          'Enter the 6-character invite code from your friend.',
        'INSUFFICIENT_BRAIN_POINTS' =>
          'You need more Brain Points before using that powerup.',
        'POWERUP_NOT_YOUR_TURN' => 'Powerups can only be used on your turn.',
        'POWERUP_TARGET_OCCUPIED' =>
          'Choose an empty square for the revived pawn.',
        'NO_PAWN_TO_REVIVE' => 'You do not have a captured pawn to revive yet.',
        _ => exception.message,
      };
    }

    final raw = exception.toString().toLowerCase();
    if (raw.contains('failed to fetch') ||
        raw.contains('socketexception') ||
        raw.contains('clientexception') ||
        raw.contains('xmlhttprequest')) {
      return 'Could not reach the match server. Check your connection and try again.';
    }
    return 'Something went wrong. Try again in a few seconds.';
  }

  @override
  void dispose() {
    _profileSaveDebounce?.cancel();
    _disconnectBrainPolling();
    _socket?.disconnect();
    super.dispose();
  }
}
