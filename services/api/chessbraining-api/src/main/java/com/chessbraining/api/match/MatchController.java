package com.chessbraining.api.match;

import java.util.List;
import java.util.Map;

import com.chessbraining.api.chess.LegalMoveResponse;
import com.chessbraining.api.websocket.MatchRealtimeService;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/matches")
public class MatchController {

	private final MatchService matchService;
	private final MatchRealtimeService realtimeService;
	private final BotService botService;

	public MatchController(MatchService matchService, MatchRealtimeService realtimeService, BotService botService) {
		this.matchService = matchService;
		this.realtimeService = realtimeService;
		this.botService = botService;
	}

	@PostMapping
	public MatchResponse createMatch(@RequestBody(required = false) CreateMatchRequest request) {
		MatchResponse response = matchService.createMatch(request);
		realtimeService.publishMatchState(response);
		return response;
	}

	@PostMapping("/quickplay")
	public MatchResponse quickplay(@RequestBody(required = false) CreateMatchRequest request) {
		MatchResponse response = matchService.quickplay(request);
		realtimeService.publishMatchState(response);
		return response;
	}

	@PostMapping("/bot")
	public MatchResponse createBotMatch(@RequestBody(required = false) CreateBotMatchRequest request) {
		MatchResponse response = botService.createBotMatch(request);
		realtimeService.publishMatchState(response);
		return response;
	}

	@PostMapping("/join")
	public MatchResponse joinMatch(@RequestBody JoinMatchRequest request) {
		MatchResponse response = matchService.joinMatch(request);
		realtimeService.publishMatchState(response);
		return response;
	}

	@GetMapping("/{matchId}")
	public MatchResponse getMatch(@PathVariable String matchId) {
		MatchResponse response = matchService.getMatch(matchId);
		// Reconnects also recover bot jobs lost during an instance restart.
		botService.scheduleContinuation(response);
		if (response.status() == MatchStatus.COMPLETED) {
			realtimeService.publishMatchState(response);
		}
		return response;
	}

	@GetMapping("/{matchId}/legal-moves")
	public List<LegalMoveResponse> legalMoves(
			@PathVariable String matchId,
			@RequestParam String playerId) {
		com.chessbraining.api.auth.PlayerGuard.check(playerId);
		return matchService.legalMoves(matchId, playerId);
	}

	@PostMapping("/{matchId}/moves")
	public MatchResponse submitMove(
			@PathVariable String matchId,
			@RequestBody SubmitMoveRequest request) {
		MatchResponse response = matchService.submitMove(matchId, request);
		realtimeService.publishMatchState(response);
		botService.scheduleContinuation(response);
		return response;
	}

	@PostMapping("/{matchId}/resign")
	public MatchResponse resign(
			@PathVariable String matchId,
			@RequestBody Map<String, String> request) {
		MatchResponse response = matchService.resign(matchId, request.get("playerId"));
		realtimeService.publishMatchState(response);
		return response;
	}

	@PostMapping("/{matchId}/cancel")
	public void cancelWaitingMatch(@PathVariable String matchId, @RequestBody RematchRequest request) {
		matchService.cancelWaitingMatch(matchId, request.playerId());
	}

	@PostMapping("/{matchId}/rematch")
	public MatchResponse rematch(
			@PathVariable String matchId,
			@RequestBody Map<String, String> request) {
		MatchResponse response = matchService.requestRematch(matchId, request.get("playerId"));
		realtimeService.publishMatchState(response);
		if (response.rematchMatchId() != null && !response.rematchMatchId().isBlank()) {
			MatchResponse rematch = matchService.getMatch(response.rematchMatchId());
			realtimeService.publishMatchState(rematch);
			botService.scheduleContinuation(rematch);
		}
		return response;
	}
}
