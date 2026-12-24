import type { Dispatch, SetStateAction, PointerEvent } from "react";

type Cell = { row: number; col: number };
export type Trail = {
  rows: number;
  cols: number;
  dots: Cell[];
  walls?: { a: Cell; b: Cell }[];
};
const same = (p: Cell, r: number, c: number) => p.row === r && p.col === c;

export function selectCell(p: Trail, path: number[][], r: number, c: number) {
  if (!path.length) return extend(p, path, r, c);
  const index = path.findIndex(([y, x]) => y === r && x === c);
  if (index < 0) return [];
  return index === path.length - 1 ? path : path.slice(0, index + 1);
}

export function extend(p: Trail, path: number[][], r: number, c: number) {
  if (r < 0 || c < 0 || r >= p.rows || c >= p.cols) return path;
  const last = path.at(-1);
  if (!last) return same(p.dots[0], r, c) ? [[r, c]] : path;
  if (Math.abs(last[0] - r) + Math.abs(last[1] - c) !== 1) return path;
  const visited = path.findIndex(([y, x]) => y === r && x === c);
  if (visited >= 0)
    return visited === path.length - 2 ? path.slice(0, -1) : path;
  if (
    p.walls?.some(
      ({ a, b }) =>
        (same(a, r, c) && same(b, last[0], last[1])) ||
        (same(b, r, c) && same(a, last[0], last[1])),
    )
  )
    return path;
  const number = p.dots.findIndex((d) => same(d, r, c));
  if (number >= 0) {
    const next = p.dots.findIndex((d) => !path.some(([y, x]) => same(d, y, x)));
    if (
      number !== next ||
      (number === p.dots.length - 1 && path.length + 1 !== p.rows * p.cols)
    )
      return path;
  }
  return [...path, [r, c]];
}

export function NumberTrail({
  p,
  path,
  setPath,
  disabled,
}: {
  p: Trail;
  path: number[][];
  setPath: Dispatch<SetStateAction<number[][]>>;
  disabled: boolean;
}) {
  function trace(e: PointerEvent<HTMLDivElement>, press = false) {
    if (disabled || !e.isPrimary) return;
    const box = e.currentTarget.getBoundingClientRect();
    const r = Math.floor(((e.clientY - box.top) * p.rows) / box.height);
    const c = Math.floor(((e.clientX - box.left) * p.cols) / box.width);
    setPath((old) => {
      if (press) return selectCell(p, old, r, c);
      return old.length ? extend(p, old, r, c) : old;
    });
  }
  return (
    <>
      <div
        className="dot-grid"
        style={{
          gridTemplateColumns: `repeat(${p.cols}, minmax(0, 1fr))`,
          gridTemplateRows: `repeat(${p.rows}, minmax(0, 1fr))`,
        }}
        onPointerDown={(e) => {
          if (!disabled && e.isPrimary && e.button === 0) {
            e.currentTarget.setPointerCapture(e.pointerId);
            trace(e, true);
          }
        }}
        onPointerMove={(e) => {
          if (e.currentTarget.hasPointerCapture(e.pointerId)) trace(e);
        }}
      >
        {Array.from({ length: p.rows * p.cols }, (_, i) => {
          const r = Math.floor(i / p.cols),
            c = i % p.cols;
          const n = p.dots.findIndex((d) => same(d, r, c)) + 1;
          return (
            <button
              key={i}
              disabled={disabled}
              aria-label={
                "Dot row " +
                (r + 1) +
                " column " +
                (c + 1) +
                (n ? " checkpoint " + n : "")
              }
              className={
                path.some(([y, x]) => y === r && x === c) ? "dot-path" : ""
              }
              onClick={(e) => {
                if (e.detail === 0) setPath((old) => selectCell(p, old, r, c));
              }}
            >
              {n > 0 && <span>{n}</span>}
            </button>
          );
        })}
        <svg aria-hidden="true" viewBox={"0 0 " + p.cols + " " + p.rows}>
          <polyline
            points={path.map(([r, c]) => c + 0.5 + "," + (r + 0.5)).join(" ")}
            fill="none"
            stroke="#a7efbc"
            strokeWidth=".24"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
          {p.walls?.map(({ a, b }, i) => {
            const x = Math.max(a.col, b.col),
              y = Math.max(a.row, b.row);
            return (
              <line
                key={i}
                x1={x}
                y1={y}
                x2={x + Number(a.col === b.col)}
                y2={y + Number(a.row === b.row)}
                stroke="#ffc379"
                strokeWidth=".095"
                strokeLinecap="round"
              />
            );
          })}
        </svg>
      </div>
      <div className="trail-progress">
        {path.length} / {p.rows * p.cols} cells / Tap the trail to rewind
      </div>
    </>
  );
}
