import { test, expect } from "@playwright/test";
import { type Page } from "@playwright/test";
import { loginStaff } from "./_fixtures";

/** Switch the working role through the header pill (the only way to change it). */
async function switchRole(page: Page, label: string) {
  await page.getByRole("button", { name: /^Switch role, currently/ }).click();
  await page.getByRole("menuitemradio", { name: new RegExp(label) }).click();
  await expect(page.getByRole("button", { name: `Switch role, currently ${label}` })).toBeVisible();
}

// Every pipeline queue lives on /staff/applications, gated per role by RoleQueues.
//
// These assertions were rewritten for the revamp: V45 deleted KYC_APPROVER and the Credit Head's
// counter-approval (the executive's sanction is final), and V48 deleted the accountant's
// disbursement hop. The old spec asserted on "Applications awaiting KYC clearance", "Credit head
// decision" and "Transfers to confirm" — three panels the product no longer has — so five of these
// tests failed against a correctly-working app.
// Phase 10 (DhanNow) put each role's queues on a desk whose page title comes from the nav
// (staff-nav.ts labelFor), e.g. "Credit desk · all files". Assert on that title and the desk's own panels.
test.describe("RBAC", () => {
  test("Credit executive gets the review queue but not the head's assign queue", async ({ page }) => {
    await loginStaff(page, "CREDIT_EXECUTIVE");
    await page.goto("/staff/applications");
    await expect(page.getByText("Credit review — accept, reject or park")).toBeVisible();
    await expect(page.getByText("Credit queue — assign an executive")).toHaveCount(0);
  });

  test("Credit head gets the assign queue", async ({ page }) => {
    await loginStaff(page, "CREDIT_HEAD");
    await page.goto("/staff/applications");
    await expect(page.getByRole("heading", { name: "Credit desk · all files" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Unallocated" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Assigned to me" })).toBeVisible();
  });

  test("ADMIN lands on Administrator and sees the credit queues only after switching", async ({ page }) => {
    await loginStaff(page, "ADMIN");
    await page.goto("/staff/applications");
    await expect(page.getByRole("button", { name: "Switch role, currently Administrator" })).toBeVisible();
    await switchRole(page, "Credit Head");
    await page.goto("/staff/applications");
    await expect(page.getByRole("heading", { name: "Credit desk · all files" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Unallocated" })).toBeVisible();
    await expect(page.getByText("Credit review — accept, reject or park")).toHaveCount(0);
    await switchRole(page, "Credit Executive");
    await page.goto("/staff/applications");
    await expect(page.getByRole("heading", { name: "My credit files" })).toBeVisible();
    await expect(page.getByText("Credit review — accept, reject or park")).toBeVisible();
    await expect(page.getByRole("heading", { name: "Unallocated" })).toHaveCount(0);
  });

  test("Disbursement head gets the three release panels", async ({ page }) => {
    await loginStaff(page, "DISBURSEMENT_HEAD");
    await page.goto("/staff/applications");
    await expect(page.getByRole("heading", { name: "Disbursal queue" })).toBeVisible();
    // The desk is tabbed: fast-track (open by default), standard, failed, past.
    await expect(page.getByRole("tab", { name: /Pre-approved fast-track/ })).toBeVisible();
    await expect(page.getByRole("tab", { name: /Standard disbursement/ })).toBeVisible();
    await expect(page.getByRole("tab", { name: /Failed — retry/ })).toBeVisible();
  });

  /**
   * Since V48 the Accountant has NO disbursement step — the Disbursement Head's transaction id is
   * the validation. What is left is money coming back in.
   */
  test("Accountant gets the two money-in queues and no transfers queue", async ({ page }) => {
    await loginStaff(page, "ACCOUNTANT");
    await page.goto("/staff/applications");
    // "Repayments to verify" is the page title and the nav label too, so look for the panel heading.
    await expect(page.getByRole("heading", { name: "Repayments to verify" }).first()).toBeVisible();
    await expect(page.getByRole("heading", { name: "Collections payments to validate" })).toBeVisible();
    await expect(page.getByText("Transfers to confirm")).toHaveCount(0);
  });

  /**
   * The same assertion on the DASHBOARD, which is a separate page with its own per-role copy.
   * Checking only /staff/applications was not enough: the retired "Transfers to confirm" wording
   * survived on the dashboard's "Your work" card for the whole of V48, and the accountant's help
   * text still described confirming a bank transfer that activates the loan — a step that role no
   * longer has. A queue can be deleted while the label pointing at it is left behind.
   */
  test("Accountant's dashboard names repayments, not the retired transfer step", async ({ page }) => {
    await loginStaff(page, "ACCOUNTANT");
    await page.goto("/staff/dashboard");
    // The label renders twice (the "Your work" card and the queue card under it) — hence .first().
    await expect(page.getByText("Repayments to verify").first()).toBeVisible();
    await expect(page.getByText("Transfers to confirm")).toHaveCount(0);
  });

  /**
   * The Disbursement Head's own help text must not promise the retired hop either: since V48 the
   * transaction id is required, so "approve without one to send it to the accountant" described a
   * path the backend now rejects with TXN_REF_REQUIRED.
   *
   * <p>The assertion is POSITIVE on purpose. That copy lives in an InfoTooltip, which renders its
   * content only while open (`{open && …}`), so a bare `toHaveCount(0)` on the stale phrase passes
   * whether the wording is right or wrong — it is absent either way. Opening the tooltip and
   * asserting what it actually says is the only form of this test that can fail.
   */
  test("Disbursement head's dashboard help text states the transaction id is required", async ({ page }) => {
    await loginStaff(page, "DISBURSEMENT_HEAD");
    await page.goto("/staff/dashboard");
    await expect(page.getByText("Approved loans to release").first()).toBeVisible();

    // hover, not click: the wrapper opens on mouseenter and the button's onClick toggles, so a
    // click (which hovers first) opens and then immediately closes it again.
    await page.getByRole("button", { name: "More information" }).first().hover();
    const tip = page.getByRole("tooltip").first();
    await expect(tip).toBeVisible();
    await expect(tip).toContainText(/transaction id is required/i);
    await expect(tip).not.toContainText(/send it to the accountant/i);
  });

  test("Accountant does not get the credit queues", async ({ page }) => {
    await loginStaff(page, "ACCOUNTANT");
    await page.goto("/staff/applications");
    await expect(page.getByText("Credit review — accept, reject or park")).toHaveCount(0);
    await expect(page.getByText("Credit queue — assign an executive")).toHaveCount(0);
  });

  /** A settlement concedes debt, so only the Collection Head sees the release queue. */
  test("Collection head gets the settlement-payment approval queue, the executive does not", async ({ page }) => {
    await loginStaff(page, "COLLECTION_HEAD");
    await page.goto("/staff/applications");
    await expect(page.getByText("Settlement payments to approve")).toBeVisible();

    await loginStaff(page, "COLLECTION_EXECUTIVE");
    await page.goto("/staff/applications");
    await expect(page.getByText("Settlement payments to approve")).toHaveCount(0);
  });

  // Collections works the same single workbench: the awaiting-repayment split + the DPD grid that
  // used to live on the removed /staff/collections/buckets page.
  test("Collection head gets the overdue/active split, the DPD buckets and an assign picker", async ({ page }) => {
    await loginStaff(page, "COLLECTION_HEAD");
    await page.goto("/staff/applications");
    await expect(page.getByRole("heading", { name: "Awaiting repayment" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Overdue", exact: true })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Active", exact: true })).toBeVisible();
    // The DPD grid moved to /staff/collections (Phase 10b), so it is not asserted here.
    // Assigning is a Head action — the picker must be on the row, not behind a second page. It only
    // shows on a loan row, so check it when the queue has one (the CI database has none).
    if ((await page.getByRole("row").count()) > 1) {
      await expect(page.getByLabel("Collections executive").first()).toBeVisible();
    }
  });

  test("Collection executive sees the queues but cannot assign", async ({ page }) => {
    await loginStaff(page, "COLLECTION_EXECUTIVE");
    await page.goto("/staff/applications");
    // The executive works their own tabbed repayment book, not the Head's awaiting-repayment split.
    await expect(page.getByRole("heading", { name: "My repayment book" })).toBeVisible();
    await expect(page.getByLabel("Collections executive")).toHaveCount(0);
  });

  test("non-collections role does not get the DPD buckets", async ({ page }) => {
    await loginStaff(page, "CREDIT_EXECUTIVE");
    await page.goto("/staff/applications");
    await expect(page.getByText("Collections · DPD buckets")).toHaveCount(0);
  });

  /**
   * DSA is a firewalled external-agent role (V55): no customer data, no pipeline, no other agent's
   * leads. Landing at `/staff` sends it straight to its own leads queue (it has no dashboard
   * permission at all), and the sidebar shows only the two DSA items — none of the ordinary
   * perm-less items ("Dashboard", "My decisions") that every other role sees.
   */
  test("DSA lands on its own leads queue and the sidebar shows only the DSA items", async ({ page }) => {
    await loginStaff(page, "DSA");
    await page.goto("/staff");
    await expect(page).toHaveURL(/\/staff\/dsa\/leads$/);

    await expect(page.getByRole("link", { name: "My leads" })).toBeVisible();
    await expect(page.getByRole("link", { name: "My earnings" })).toBeVisible();
    await expect(page.getByRole("link", { name: "Dashboard" })).toHaveCount(0);
    await expect(page.getByRole("link", { name: "My decisions" })).toHaveCount(0);
    await expect(page.getByRole("link", { name: "Live applications" })).toHaveCount(0);
    await expect(page.getByRole("link", { name: "Customers", exact: true })).toHaveCount(0);
  });
  test("Header shows the role pill and the staff chip", async ({ page }) => {
    await loginStaff(page, "CREDIT_HEAD");
    await page.goto("/staff/dashboard");
    await expect(page.getByRole("button", { name: "Switch role, currently Credit Head" })).toBeVisible();
    // The app_navix kit's user chip shows the name; the link carries "name · role" for assistive tech.
    const header = page.locator("header").first();
    await expect(header.getByRole("link", { name: /Priya Nair · Credit Head/ })).toBeVisible();
  });

  test("Credit head sees Assign + Reject but no Accept; switching to Credit Executive shows Accept", async ({ page }) => {
    await loginStaff(page, "CREDIT_HEAD");
    await page.goto("/staff/applications");
    await expect(page.getByRole("heading", { name: "Credit desk · all files" })).toBeVisible();
    await expect(page.getByRole("button", { name: /^Accept/ })).toHaveCount(0);
    // The row actions need at least one lead in the queue; the CI database has none.
    const rows = await page.getByRole("button", { name: /Assign|Reassign/ }).count();
    test.skip(rows === 0, "no lead in the credit queue to act on (empty CI database)");
    await expect(page.getByRole("button", { name: /Assign|Reassign/ }).first()).toBeVisible();
    await expect(page.getByRole("button", { name: /Reject/ }).first()).toBeVisible();

    await switchRole(page, "Credit Executive");
    await page.goto("/staff/applications");
    await expect(page.getByRole("button", { name: /^Accept/ }).first()).toBeVisible();
  });

  test("Administration appears only in the Admin role", async ({ page }) => {
    await loginStaff(page, "ADMIN");
    await page.goto("/staff/dashboard");
    await switchRole(page, "Credit Head");
    await expect(page.getByRole("link", { name: "Blocklist" })).toHaveCount(0);
    await switchRole(page, "Administrator");
    await expect(page.getByRole("link", { name: "Blocklist" })).toBeVisible();
  });

  test("Working role survives a reload and resets after sign-out + sign-in", async ({ page }) => {
    await loginStaff(page, "ADMIN");
    await page.goto("/staff/dashboard");
    await switchRole(page, "Accountant");
    await page.reload();
    await expect(page.getByRole("button", { name: "Switch role, currently Accountant" })).toBeVisible();

    await page.getByRole("button", { name: "Sign out" }).click();
    await page.waitForURL(/\/staff\/login/);
    await loginStaff(page, "ADMIN");
    await page.goto("/staff/dashboard");
    await expect(page.getByRole("button", { name: "Switch role, currently Administrator" })).toBeVisible();
  });
});
