package com.chessbraining.api.match;

import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;

import com.chessbraining.api.common.ApiException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

@Service
public class DotConnectPuzzleService {

	private static final int GRID_SIZE = 5;
	private static final SecureRandom RANDOM = new SecureRandom();

	public record Dot(int row, int col) {}

	public record Wall(Dot a, Dot b) {}

	public record PuzzleData(int rows, int cols, List<Dot> dots, List<Wall> walls, List<Dot> solutionPath) {}
	public record PublicPuzzle(int rows, int cols, List<Dot> dots, List<Wall> walls) {}

	public String publicPuzzle(String json) {
		try {
			var mapper = new tools.jackson.databind.ObjectMapper();
			PuzzleData puzzle = mapper.readValue(json, PuzzleData.class);
			return mapper.writeValueAsString(new PublicPuzzle(puzzle.rows(), puzzle.cols(), puzzle.dots(), puzzle.walls()));
		} catch (tools.jackson.core.JacksonException e) {
			throw new ApiException(HttpStatus.INTERNAL_SERVER_ERROR, "PUZZLE_SERIALIZE_ERROR", "Failed to prepare dot-connect puzzle.");
		}
	}

	public record PuzzleSet(List<String> puzzles, List<Integer> answers) {}

	public PuzzleSet generatePuzzleSet(int puzzleCount) {
		List<String> puzzles = new ArrayList<>();
		List<Integer> answers = new ArrayList<>();
		tools.jackson.databind.ObjectMapper mapper = new tools.jackson.databind.ObjectMapper();

		for (int i = 0; i < puzzleCount; i++) {
			PuzzleData puzzle = generatePuzzle();
			try {
				puzzles.add(mapper.writeValueAsString(puzzle));
			} catch (tools.jackson.core.JacksonException e) {
				throw new ApiException(HttpStatus.INTERNAL_SERVER_ERROR,
						"PUZZLE_SERIALIZE_ERROR", "Failed to serialize dot-connect puzzle.");
			}
			answers.add(0);
		}

		return new PuzzleSet(puzzles, answers);
	}

	public boolean validatePath(String puzzleJson, List<List<Integer>> submittedPath) {
		if (submittedPath == null || submittedPath.size() < 2) {
			return false;
		}

		PuzzleData puzzle;
		try {
			puzzle = new tools.jackson.databind.ObjectMapper().readValue(puzzleJson, PuzzleData.class);
		} catch (tools.jackson.core.JacksonException e) {
			return false;
		}

		List<Dot> submittedCells = new ArrayList<>();
		for (List<Integer> coord : submittedPath) {
			if (coord == null || coord.size() != 2 || coord.get(0) == null || coord.get(1) == null) {
				return false;
			}
			submittedCells.add(new Dot(coord.get(0), coord.get(1)));
		}

		if (submittedCells.size() != puzzle.rows() * puzzle.cols()
				|| !staysWithinBounds(submittedCells, puzzle.rows(), puzzle.cols())
				|| new HashSet<>(submittedCells).size() != submittedCells.size()
				|| !submittedCells.getFirst().equals(puzzle.dots().getFirst())
				|| !submittedCells.getLast().equals(puzzle.dots().getLast())) return false;

		int next = 0;
		Dot previous = null;
		for (Dot cell : submittedCells) {
			int checkpoint = puzzle.dots().indexOf(cell);
			if (checkpoint >= 0) {
				if (checkpoint != next) return false;
				next++;
			}
			if (previous != null) {
				if (!adjacent(previous, cell)) return false;
				if (puzzle.walls() != null && (puzzle.walls().contains(new Wall(previous, cell))
						|| puzzle.walls().contains(new Wall(cell, previous)))) return false;
			}
			previous = cell;
		}
		return next == puzzle.dots().size();
	}

	private boolean adjacent(Dot a, Dot b) {
		return Math.abs(a.row() - b.row()) + Math.abs(a.col() - b.col()) == 1;
	}

	private PuzzleData generatePuzzle() {
		List<Dot> path = new ArrayList<>();
		for (int row = 0; row < GRID_SIZE; row++) {
			for (int col = 0; col < GRID_SIZE; col++) {
				path.add(new Dot(row, row % 2 == 0 ? col : GRID_SIZE - 1 - col));
			}
		}
		// Randomize a full snake in bounded time while the match row is locked.
		// Reversing the prefix connects the old start to its chosen neighbour.
		for (int step = 0; step < 80; step++) {
			if (RANDOM.nextBoolean()) Collections.reverse(path);
			List<Integer> cuts = new ArrayList<>();
			for (int i = 2; i < path.size(); i++) {
				if (adjacent(path.getFirst(), path.get(i))) cuts.add(i);
			}
			Collections.reverse(path.subList(0, cuts.get(RANDOM.nextInt(cuts.size()))));
		}
		List<Dot> dots = new ArrayList<>();
		dots.add(path.getFirst());
		for (int i = 6; i < path.size() - 1; i += 6) {
			dots.add(path.get(i + RANDOM.nextInt(5) - 2));
		}
		dots.add(path.getLast());

		// Only place walls on edges unused by the guaranteed solution.
		List<Wall> candidates = new ArrayList<>();
		for (int i = 0; i < path.size(); i++) {
			for (int j = i + 2; j < path.size(); j++) {
				Dot a = path.get(i), b = path.get(j);
				if (adjacent(a, b)) candidates.add(new Wall(a, b));
			}
		}
		Collections.shuffle(candidates, RANDOM);
		return new PuzzleData(GRID_SIZE, GRID_SIZE, dots, candidates.subList(0, 5), path);
	}

	private boolean staysWithinBounds(List<Dot> cells, int rows, int cols) {
		for (Dot cell : cells) {
			if (cell.row() < 0 || cell.row() >= rows || cell.col() < 0 || cell.col() >= cols) {
				return false;
			}
		}
		return true;
	}
}
