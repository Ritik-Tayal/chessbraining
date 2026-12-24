import { test, expect } from "@playwright/test";

test("Google button exchanges a credential and shows rejected sign-in on mobile", async ({
  page,
}) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.route("**/auth/config", (route) =>
    route.fulfill({ json: { googleClientId: "test-client" } }),
  );
  await page.route("https://accounts.google.com/gsi/client", (route) =>
    route.fulfill({
      contentType: "application/javascript",
      body: `window.google={accounts:{id:{
      initialize(opts){this.options=opts},
      renderButton(el){
        if(this.options.client_id!=="test-client")return;
        const button=document.createElement("button");
        button.textContent="Google test";
        button.onclick=()=>this.options.callback({credential:"sample-id-token"});
        el.appendChild(button);
      }
    }}};`,
    }),
  );
  await page.route("**/auth/google", (route) =>
    route.fulfill({
      status: 401,
      json: {
        message:
          route.request().postDataJSON().credential === "sample-id-token"
            ? "Google sign-in failed."
            : "Missing credential",
      },
    }),
  );
  await page.goto(process.env.AUTH_PREVIEW_URL || "/");
  await page.getByText("Google test").click();
  await expect(page.getByRole("alert")).toContainText("Google sign-in failed.");
  await expect(page.getByLabel("Your name")).toBeVisible();
});

test("register, reload, sign out and recover the same player with email", async ({
  page,
}) => {
  const email = "knight-" + Date.now() + "@example.org";
  const password = "only-for-browser-tests";
  await page.goto(process.env.AUTH_PREVIEW_URL || "/");
  const panel = page.locator(".account-panel");
  await panel.getByRole("button", { name: "Register" }).click();
  await panel.getByLabel("Player name").fill("Night Knight");
  await panel.getByLabel("Email").fill(email);
  await panel.getByLabel("Password").fill(password);
  const registered = page.waitForResponse(
    (r) => r.url().endsWith("/profile") && r.request().method() === "GET",
  );
  await panel.getByText("Create account").click();
  const profileUrl = (await registered).url();
  expect(profileUrl).toContain("/players/acct_");
  const profile = page.getByRole("button", {
    name: "Your profile",
    exact: true,
  });
  await expect(profile).toBeVisible();
  await page.reload();
  await profile.click();
  await expect(panel).toContainText(email);
  await panel.getByText("Sign out").click();
  await expect(page.getByLabel("Your name")).toBeVisible();
  await panel.getByText("Sign in", { exact: true }).click();
  await panel.getByLabel("Email").fill(email);
  await panel.getByLabel("Password").fill("incorrect");
  await panel.locator("form button").click();
  await expect(panel.getByRole("alert")).toContainText("Incorrect");
  await panel.getByLabel("Password").fill(password);
  const restored = page.waitForResponse(
    (r) => r.url() === profileUrl && r.request().method() === "GET",
  );
  await panel.locator("form button").click();
  expect((await restored).status()).toBe(200);
  await expect(profile).toBeVisible();
  await page.getByRole("button", { name: "Brain arena", exact: true }).click();
  await page.locator(".mode").filter({ hasText: "Number Trail" }).click();
  await page
    .getByRole("button", { name: "Create brain match", exact: true })
    .click();
  await expect(page.locator(".invite-code")).toBeVisible();
  await page.getByRole("button", { name: "Cancel match", exact: true }).click();
  await expect(page.locator(".invite-code")).toHaveCount(0);
});

test("signing out restores the original guest", async ({ page }) => {
  await page.goto(process.env.AUTH_PREVIEW_URL || "/");
  await page.getByLabel("Your name").fill("Original guest");
  await page.getByRole("button", { name: "Let's play", exact: true }).click();
  const profile = page.getByRole("button", {
    name: "Your profile",
    exact: true,
  });
  await profile.click();
  const panel = page.locator(".account-panel");
  await panel.getByRole("button", { name: "Register" }).click();
  await panel.getByLabel("Player name").fill("New player");
  await panel.getByLabel("Email").fill("guest-" + Date.now() + "@example.org");
  await panel.getByLabel("Password").fill("browser-test-only");
  await panel.getByText("Create account").click();
  await expect(page.locator(".profile-button")).toContainText("New player");
  await profile.click();
  await panel.getByText("Sign out").click();
  await expect(page.locator(".profile-button")).toContainText("Original guest");
});
