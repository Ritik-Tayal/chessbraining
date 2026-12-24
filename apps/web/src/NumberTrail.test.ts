import { expect, it } from "vitest";
import { extend, selectCell } from "./NumberTrail";

const a = { row: 0, col: 0 },
  b = { row: 0, col: 1 },
  c = { row: 0, col: 2 },
  d = { row: 1, col: 0 };
const puzzle = {
  rows: 2,
  cols: 3,
  dots: [a, b, c, d],
  walls: [{ a: { row: 1, col: 1 }, b }],
};
it("rejects a wrong start, skipped clue, diagonal, wall and early finish", () => {
  expect(extend(puzzle, [], 0, 1)).toEqual([]);
  const start = extend(puzzle, [], 0, 0);
  expect(extend(puzzle, start, 1, 1)).toBe(start);
  expect(extend(puzzle, start, 1, 0)).toBe(start);
  expect(extend({ ...puzzle, dots: [a, c, b, d] }, start, 0, 1)).toBe(start);
  const second = extend(puzzle, start, 0, 1);
  expect(extend(puzzle, second, 1, 1)).toBe(second);
  expect(extend(puzzle, second, 0, 0)).toEqual(start);
});
it("rewinds to a selected cell and allows continuing from it", () => {
  const path = [
    [0, 0],
    [0, 1],
    [0, 2],
    [1, 2],
    [1, 1],
  ];
  const trimmed = selectCell(puzzle, path, 0, 1);
  expect(trimmed).toEqual(path.slice(0, 2));
  expect(extend(puzzle, trimmed, 0, 2)).toEqual(path.slice(0, 3));
  expect(selectCell(puzzle, path, 0, 0)).toEqual([[0, 0]]);
  expect(selectCell(puzzle, path, 1, 1)).toBe(path);
});

it("resets on any unvisited tap, even a legal next step", () => {
  const start = selectCell(puzzle, [], 0, 0);
  expect(start).toEqual([[0, 0]]);
  expect(selectCell(puzzle, start, 0, 1)).toEqual([]);
  expect(selectCell(puzzle, start, 1, 2)).toEqual([]);
  expect(extend(puzzle, start, 0, 1)).toHaveLength(2);
});

it("allows full coverage and blocks revisits", () => {
  const route = [
    [0, 0],
    [0, 1],
    [0, 2],
    [1, 2],
    [1, 1],
    [1, 0],
  ];
  const path = route.reduce<number[][]>(
    (old, [r, c]) => extend(puzzle, old, r, c),
    [],
  );
  expect(path).toEqual(route);
  expect(extend(puzzle, path, 0, 0)).toBe(path);
});
