package com.chessbraining.api.match;

public record RematchRequest(String playerId) implements PlayerCommand {
}
