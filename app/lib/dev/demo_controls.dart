import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/api/api.dart';
import '../core/theme/theme.dart';
import '../core/widgets/widgets.dart';

/// Pages no journey state opens by itself.
const demoOtherPages = {
  'Applications paused (E13)': '/apply',
  'Confirm your address (B7)': '/loan/address',
  'Auto-repayment (B11)': '/loan/mandate',
  'Session expired (E5)': '/session-expired',
  'Too many codes (E7)': '/otp-locked',
  'Upload problem (E8)': '/upload-error',
  'Camera blocked (E9)': '/camera-denied',
  'Not eligible (E11)': '/not-eligible',
  'Payment not matched (E12)': '/payment-rejected',
  'Update required': '/update',
  'No internet (E3)': '/offline',
  'Server error (E4)': '/error',
  'First-loan walkthrough (F3)': '/walkthrough',
};

/// Demo-only: jump the in-memory server to any journey state so every board can be shown.
/// Reached from Settings (D2), the demo strip on each gate and by long-pressing the logo on Welcome.
/// Removed with the demo API.
class DemoControls extends StatelessWidget {
  const DemoControls({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: api,
        builder: (context, _) => DnPage(
          title: 'Demo states',
          subtitle: 'Pick a state, then the app opens where the server journey sends it.',
          back: true,
          children: [
            DnTile(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final s in Scenario.values)
                  DnListRow(
                    first: s.index == 0,
                    title: s.label,
                    trailing: s == demo.scenario ? const DnPill('Now', tone: DnTone.cobalt) : null,
                    onTap: () {
                      demo.setScenario(s);
                      context.go('/');
                    },
                  ),
              ]),
            ),
            const SizedBox(height: 16),
            Row(children: [
              const Expanded(child: Text('Simulate no internet', style: DnText.strong)),
              DnSwitch(value: demo.offline, label: 'Simulate no internet', onChanged: (v) => demo.offline = v),
            ]),
            if (api.loan?.repayment == Repayment.pendingVerification) ...[
              const SizedBox(height: 12),
              DnButton.dark('Accountant verifies the payment', block: true, onPressed: () {
                demo.demoVerifyPayment();
                context.go('/dashboard');
              }),
            ],
            const SizedBox(height: 12),
            DnButton.outline('UI kit gallery', block: true, onPressed: () => context.push('/kit')),
            const SizedBox(height: 16),
            const DnCaps('Other pages'),
            const SizedBox(height: 6),
            DnTile(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final (i, MapEntry(:key, :value)) in demoOtherPages.entries.indexed) DnListRow(first: i == 0, title: key, onTap: () => context.push(value)),
              ]),
            ),
            const SizedBox(height: 12),
            const Text('Codes: any 6 digits pass, 000000 fails. Passwords: 6–10 characters with a letter, a digit and a symbol.', style: DnText.hint),
          ],
        ),
      );
}
