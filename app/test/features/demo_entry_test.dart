import 'package:dhannow/core/api/api.dart';
import 'package:dhannow/core/router.dart';
import 'package:dhannow/core/theme/theme.dart';
import 'package:dhannow/dev/demo_controls.dart';
import 'package:dhannow/dev/demo_entry.dart';
import 'package:dhannow/features/onboarding/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _entry = 'Demo entry';

/// Everything but the demo server: the strip must render nothing there.
class _RealServer extends Api {
  @override
  Stage get stage => Stage.inReview;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// A fresh copy of the app's router for each test, so no test inherits another's page.
late GoRouter _router;

String get _at => _router.routerDelegate.currentConfiguration.last.matchedLocation;

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _open(WidgetTester t, String path) async {
  t.view.physicalSize = const Size(412 * 3, 915 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  _router = GoRouter(navigatorKey: rootNav, initialLocation: path, routes: router.configuration.routes);
  addTearDown(_router.dispose);
  await t.pumpWidget(MaterialApp.router(theme: dnTheme(), routerConfig: _router));
  await _settle(t);
}

Future<void> _tap(WidgetTester t, String label) async {
  if (find.text(label).evaluate().isEmpty) await t.scrollUntilVisible(find.text(label), 300, scrollable: find.byType(Scrollable).first);
  final f = find.text(label).last;
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _settle(t);
}

void main() {
  late DemoApi server;

  setUp(() {
    demoEntryOn = true;
    server = DemoApi()..latency = Duration.zero;
    api = server;
    savedSteps.clear();
  });

  testWidgets('sign-up to an active loan and closure: a tap at each gate, no typing', (t) async {
    await _open(t, '/signup/start');
    // Each row: where the app must be, then the one thing to tap there.
    for (final (at, tap) in const [
      ('/signup/start', _entry),
      ('/signup/otp', _entry),
      ('/signup/set-password', _entry),
      ('/signup/employment', _entry),
      ('/signup/employer', _entry),
      ('/signup/email', _entry),
      ('/signup/bank', _entry),
      ('/signup/payslips', _entry),
      ('/signup/aadhaar', _entry),
      ('/signup/pan-card', _entry),
      ('/signup/consent', _entry),
      ('/signup/submitted', 'Credit team approves'),
      ('/loan/amount', 'Continue with ₹1,000'),
      ('/loan/repayment-date', 'Continue'),
      ('/loan/digilocker', _entry),
      ('/loan/references', _entry),
      ('/loan/summary', 'Looks right, continue'),
      ('/loan/kfs', _entry),
      ('/loan/selfie', 'Start camera'),
      ('/loan/selfie/capture', _entry),
      ('/loan/sanction-letter', _entry),
      ('/loan/sanctioned', 'Continue'),
      ('/loan/disbursal-account', 'Confirm this account'),
      ('/loan/status', 'Accountant confirms the money'),
    ]) {
      expect(_at, at);
      await _tap(t, tap);
    }
    expect(_at, '/dashboard');
    expect(api.stage, Stage.active);
    expect(api.loan!.daysLeft, 14, reason: 'Day 0 is the confirmation date, so all 14 days are left');
    expect((await api.loans()).length, 1, reason: 'A new sign-up has no earlier loans');
    expect((await api.transactions()).single.title, 'Loan money received');

    await api.submitPayment(utr: '429011238867', paidOn: DateTime.now(), paise: 100000);
    await _settle(t);
    await _tap(t, 'Accountant verifies the payment');
    expect(api.stage, Stage.closed);

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the made-up details pass the sign-up checks', (t) async {
    await _open(t, '/signup/start');
    await _tap(t, _entry);
    expect(saved('start')['pan'], DemoData.pan);
    expect(aadhaarError(DemoData.aadhaar), isNull);
    expect(passwordError(DemoData.password), isNull);
    await t.pumpWidget(const SizedBox());
  });

  // The gates off the straight path. Rows: start, the screens' stage, then where a tap lands.
  for (final (from, scenario, to) in const [
    ('/login', Scenario.newUser, '/dashboard'),
    ('/reset-password', Scenario.newUser, '/dashboard'),
    ('/session-expired', Scenario.newUser, '/resume'),
    ('/signup/self-employed', Scenario.newUser, '/not-eligible'),
    ('/apply', Scenario.newUser, '/apply/submitted'),
    ('/loan/digilocker/upload', Scenario.offer, '/loan/references'),
    ('/loan/address', Scenario.offer, '/loan/sanction-letter'),
    ('/loan/sign-draw', Scenario.offer, '/loan/sanctioned'),
    ('/loan/disbursal-account/other', Scenario.offer, '/loan/status'),
  ]) {
    testWidgets('demo entry on $from lands on $to', (t) async {
      server.setScenario(scenario);
      await _open(t, from);
      await _tap(t, _entry);
      expect(_at, to);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('forgot password takes two taps, one for each part of the form', (t) async {
    await _open(t, '/forgot-password');
    await _tap(t, _entry);
    expect(_at, '/forgot-password');
    await _tap(t, _entry);
    expect(_at, '/reset-password');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the credit team can also ask a question or reject', (t) async {
    server.demoDecide(Scenario.inReview);
    await _open(t, '/signup/submitted');
    await _tap(t, 'Asks a security question');
    expect(_at, '/credit-question');
    await _tap(t, _entry);
    expect(find.text('All done — thank you'), findsOneWidget);
    expect(api.stage, Stage.inReview);

    _router.go('/signup/submitted');
    await _settle(t);
    await _tap(t, 'Credit team rejects');
    expect(_at, '/application-rejected');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('skipping the password still leaves the borrower signed in', (t) async {
    await api.verifyOtp(DemoData.otp);
    expect(api.signedIn, isTrue);
    await api.logout();
    await api.verifyOtp(DemoData.otp, purpose: OtpFor.consent);
    expect(api.signedIn, isFalse, reason: 'Only a sign-in code signs in');
  });

  testWidgets('every page listed under Other pages opens', (t) async {
    await _open(t, '/demo');
    await _tap(t, 'Applications paused (E13)');
    expect(_at, '/apply');
    for (final path in demoOtherPages.values) {
      _router.go(path);
      await _settle(t);
      expect(_at, path);
      expect(t.takeException(), isNull, reason: path);
    }
    await t.pumpWidget(const SizedBox());
  });

  test('only the demo build turns it on', () => expect(demoMode, isFalse, reason: 'flutter test runs without DEMO=true, like a real build'));

  testWidgets('a real server shows no demo entry at any gate, even if switched on', (t) async {
    api = _RealServer();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: Column(children: [DemoEntry(() {}), const DemoStaffEntry()])),
    ));
    expect(find.text(_entry), findsNothing);
    expect(find.text('Demo mode'), findsNothing);
    expect(find.text('Credit team approves'), findsNothing);
  });
}
