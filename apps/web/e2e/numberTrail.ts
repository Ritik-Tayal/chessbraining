import { expect, type Page } from "@playwright/test";

export async function solveTrail(page: Page) {
  const buttons = page.locator(".dot-grid button");
  await buttons.first().waitFor();
  const clues = (await buttons.allTextContents()).map(Number);
  const size = Math.sqrt(clues.length);
  const walls = await page.locator(".dot-grid line").evaluateAll((lines) =>
    lines.map((line) => {
      const [x, y, endX] = ["x1", "y1", "x2"].map((key) =>
        Number(line.getAttribute(key)),
      );
      const side = Math.sqrt(
        line.closest(".dot-grid")!.querySelectorAll("button").length,
      );
      const cell = y * side + x;
      return [cell, cell - (endX === x ? 1 : side)];
    }),
  );
  const path: number[] = [];
  function search(cell: number, next: number): boolean {
    if (clues[cell] && clues[cell] !== next) return false;
    if (clues[cell] === Math.max(...clues) && path.length !== clues.length - 1)
      return false;
    path.push(cell);
    if (path.length === clues.length) return true;
    for (const n of [cell - size, cell + size, cell - 1, cell + 1]) {
      if (
        n < 0 ||
        n >= clues.length ||
        path.includes(n) ||
        Math.abs((n % size) - (cell % size)) > 1
      )
        continue;
      if (walls.some((pair) => pair.includes(n) && pair.includes(cell)))
        continue;
      if (search(n, next + Number(!!clues[cell]))) return true;
    }
    path.pop();
    return false;
  }
  if (!search(clues.indexOf(1), 1)) throw Error("Unsolvable trail");
  const grid = page.locator(".dot-grid");
  await grid.scrollIntoViewIfNeeded();
  const box = (await grid.boundingBox())!;
  const move = (cell: number) =>
    page.mouse.move(
      box.x + (((cell % size) + 0.5) * box.width) / size,
      box.y + ((Math.floor(cell / size) + 0.5) * box.height) / size,
    );
  await move(path[0]);
  await page.mouse.down();
  for (const cell of path.slice(1, 5)) await move(cell);
  await page.mouse.up();
  await buttons.nth(path[1]).click();
  await expect(grid.locator(".dot-path")).toHaveCount(2);
  await buttons.nth(path[2]).click();
  await expect(grid.locator(".dot-path")).toHaveCount(0);
  const accepted = page.waitForResponse(
    (r) => r.url().endsWith("/paths") && r.request().method() === "POST",
    { timeout: 5000 },
  );
  await move(path[0]);
  await page.mouse.down();
  for (const cell of path.slice(1)) await move(cell);
  await page.mouse.up();
  expect((await accepted).ok()).toBe(true);
  await expect(page.locator(".trail-progress")).toContainText("0 / 25 cells");
}
