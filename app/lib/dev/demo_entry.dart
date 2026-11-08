import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/api/api.dart';
import '../core/theme/theme.dart';
import '../core/theme/tokens.dart';
import '../core/widgets/widgets.dart';

/// The made-up borrower every demo gate fills in. It matches the demo server's customer, so the
/// profile shows what the steps "sent", and passes the screens' own checks.
abstract final class DemoData {
  static const name = 'Aarav Sharma';
  static const pan = 'ABCPS1234K';
  static const mobile = '9876543210';
  static const otp = '123456';
  static const password = 'Test-123';
  static const company = 'Acme Logistics Pvt Ltd';
  static const salary = '35000';
  static const annualIncome = '420000';
  static const email = 'aarav.s@example.com';
  static const workEmail = 'aarav.s@acme.example.com';
  static const bank = 'HDFC Bank';
  static const account = '50100012345678';
  static const ifsc = 'HDFC0001234';
  static const aadhaar = '999999974821';
  static const address = '14, Sector 21, Dwarka, New Delhi 110075';
  static final dob = DateTime(1996, 3, 12);
}

/// On only in the demo build (`--dart-define=DEMO=true`), so a real build can't show it. Widget tests
/// run on the demo server too, but check the screens as borrowers get them; demo_entry_test turns it on.
bool demoEntryOn = demoMode;

/// Demo build only: a gate's way through, with [DemoData].
class DemoEntry extends StatelessWidget {
  DemoEntry(VoidCallback? onTap, {super.key}) : options = {'Demo entry': onTap};

  /// Button label to what it does; null disables it while a call runs.
  const DemoEntry.options(this.options, {super.key});

  final Map<String, VoidCallback?> options;

  @override
  Widget build(BuildContext context) {
    if (!demoEntryOn || !demoControls) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: DnTokens.warnBg,
        borderRadius: BorderRadius.circular(DnTokens.r),
        border: Border.all(color: DnTokens.warnLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text('Demo mode', style: DnText.hint.copyWith(fontWeight: FontWeight.w600, color: DnTokens.warnInk)),
              DnButton.text('All states', onPressed: () => context.push('/demo')),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [for (final MapEntry(:key, :value) in options.entries) DnButton.outline(key, size: DnButtonSize.xs, onPressed: value)],
          ),
        ],
      ),
    );
  }
}

/// Demo build only: the staff decision the app is waiting on (credit team, Accountant), as a tap.
class DemoStaffEntry extends StatelessWidget {
  const DemoStaffEntry({super.key});

  @override
  Widget build(BuildContext context) {
    if (!demoEntryOn || !demoControls) return const SizedBox.shrink();
    void decide(Scenario s, String route) {
      demo.demoDecide(s);
      context.go(route);
    }

    // Used as a const child, so it has to listen itself: a parent's rebuild would not reach it.
    return ListenableBuilder(
      listenable: api,
      builder: (context, _) => switch (api.stage) {
        Stage.inReview => DemoEntry.options({
          'Credit team approves': () => decide(Scenario.offer, '/loan/amount'),
          'Asks a security question': () => decide(Scenario.question, '/credit-question'),
          'Credit team rejects': () => decide(Scenario.rejected, '/application-rejected'),
        }),
        Stage.disbursal => DemoEntry.options({
          'Accountant confirms the money': () {
            demo.demoConfirmDisbursal();
            context.go('/dashboard');
          },
        }),
        _ when api.loan?.repayment == Repayment.pendingVerification => DemoEntry.options({
          'Accountant verifies the payment': () {
            demo.demoVerifyPayment();
            context.go('/dashboard');
          },
        }),
        _ => const SizedBox.shrink(),
      },
    );
  }
}
