import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite/sqflite.dart' show deleteDatabase;

import 'account_session.dart';
import 'account_sheet.dart';
import 'budget_page.dart';
import 'financial_sync.dart';
import 'financial_sync_dialog.dart';
import 'group_jars_page.dart';
import 'ledger_page.dart';
import 'overview_sections.dart';
import 'reminder_notifications.dart';
import 'savings_forms.dart';
import 'savings_plan.dart';
import 'savings_plan_page.dart';
import 'savings_rules_page.dart';
import 'savings_store.dart';
import 'statistics_page.dart';

void main() => runApp(const SavingsApp());

const _green = Color(0xFF08756B);
const _ink = Color(0xFF123733);
const _canvas = Color(0xFFF3F8F6);
const _border = Color(0xFFCEE5DF);

class SavingsApp extends StatefulWidget {
  const SavingsApp({super.key, this.databasePath, this.now});

  final String? databasePath;
  final DateTime Function()? now;

  @override
  State<SavingsApp> createState() => _SavingsAppState();
}

class _SavingsAppState extends State<SavingsApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final _api = AccountApi();
  final _vault = AccountVault();
  AccountSession? _session;
  SavingsStore? _currentStore;
  Timer? _sessionExpiry;
  bool _changingAccount = false;
  late final _notifications = widget.databasePath == null
      ? ReminderNotifications()
      : null;
  late Future<SavingsStore> _store = _restore();
  AppLifecycleListener? _accountLifecycle;

  @override
  void initState() {
    super.initState();
    if (widget.databasePath == null) {
      _accountLifecycle = AppLifecycleListener(
        onResume: () => unawaited(_validateSession()),
      );
    }
  }

  Future<SavingsStore> _restore() async {
    if (widget.databasePath != null) return _openStore();
    var session = await _vault.read(_api.origin);
    if (session != null) {
      if (session.expired) {
        await _vault.clear();
        session = null;
      } else {
        try {
          session = await _api.refresh(session);
          await _vault.save(session, _api.origin);
        } on AccountFailure catch (error) {
          if (error.code == 'invalid_session') {
            await _vault.clear();
            session = null;
          }
        }
      }
    }
    _session = session;
    await _vault.activate(session);
    _scheduleExpiry();
    return _openStore();
  }

  Future<SavingsStore> _openStore() async {
    final owner = _session?.user.id;
    final notifications = _notifications;
    final store = await SavingsStore.open(
      path:
          widget.databasePath ??
          (owner == null ? null : 'hu_tiet_kiem_$owner.db'),
      now: widget.now,
      onReminderChanged: notifications == null
          ? null
          : (jarId) => notifications.sync(jarId, owner ?? 'guest'),
    );
    _currentStore = store;
    return store;
  }

  void _scheduleExpiry() {
    _sessionExpiry?.cancel();
    final session = _session;
    if (session == null || !mounted) return;
    _sessionExpiry = Timer(session.expiresAt.difference(DateTime.now()), () {
      if (mounted) _switchSession(null);
    });
  }

  Future<void> _validateSession() async {
    final session = _session;
    if (session == null || _changingAccount) return;
    if (session.expired) {
      _switchSession(null);
      return;
    }
    try {
      await _api.refresh(session);
    } on AccountFailure catch (error) {
      if (mounted &&
          identical(session, _session) &&
          !_changingAccount &&
          error.code == 'invalid_session') {
        _switchSession(null);
      }
    } catch (_) {
      // Continue offline with the saved, unexpired account session.
    }
  }

  Future<void> _account(BuildContext context) async {
    if (_changingAccount) return;
    _changingAccount = true;
    try {
      final choice = await showAccountSheet(context, _api, _session);
      if (!mounted || choice == null) return;
      _switchSession(choice.session, revoke: choice.session == null);
    } finally {
      _changingAccount = false;
      if (mounted && _session?.expired == true) _switchSession(null);
    }
  }

  void _switchSession(AccountSession? next, {bool revoke = false}) {
    final previous = _session;
    if (next == null && previous == null) return;
    _sessionExpiry?.cancel();
    final store = _currentStore;
    _currentStore = null;
    _session = next;
    _navigator.currentState?.popUntil((route) => route.isFirst);
    final nextStore = _activateSession(store, next, revoke ? previous : null);
    setState(() {
      _store = nextStore;
    });
  }

  Future<SavingsStore> _activateSession(
    SavingsStore? previousStore,
    AccountSession? next,
    AccountSession? revoke,
  ) async {
    if (next == null) {
      await _vault.clear();
    } else {
      await _vault.save(next, _api.origin);
    }
    await _vault.activate(next);
    if (revoke != null) unawaited(_revoke(revoke));
    await previousStore?.close();
    _scheduleExpiry();
    return _openStore();
  }

  Future<void> _revoke(AccountSession session) async {
    try {
      await _api.logout(session);
    } catch (_) {
      // Local credentials have already been cleared.
    }
  }

  @override
  void dispose() {
    _accountLifecycle?.dispose();
    _sessionExpiry?.cancel();
    _notifications?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navigator,
    title: 'Hũ Tiết Kiệm',
    debugShowCheckedModeBanner: false,
    locale: const Locale('vi'),
    supportedLocales: const [Locale('vi')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: _green).copyWith(
        primary: _green,
        onPrimary: Colors.white,
        surface: Colors.white,
        onSurface: _ink,
        onSurfaceVariant: const Color(0xFF46615B),
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: const Color(0xFFF7FBF9),
        surfaceContainer: const Color(0xFFEDF5F1),
        surfaceContainerHigh: const Color(0xFFE2F0EA),
        outline: const Color(0xFF6B847C),
        outlineVariant: _border,
        primaryContainer: const Color(0xFFC9E9E0),
        onPrimaryContainer: _ink,
        secondaryContainer: const Color(0xFFDDEFE8),
        onSecondaryContainer: _ink,
      ),
      scaffoldBackgroundColor: _canvas,
      appBarTheme: const AppBarTheme(
        backgroundColor: _canvas,
        foregroundColor: _ink,
        centerTitle: false,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
      ),
    ),
    home: FutureBuilder<SavingsStore>(
      future: _store,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData) {
          return _Home(
            key: ValueKey(_session?.user.id),
            store: snapshot.data!,
            notifications: _notifications,
            profile: _session?.user,
            session: _session,
            accountApi: _api,
            onAccount: widget.databasePath == null ? _account : null,
          );
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Hũ Tiết Kiệm')),
          body: snapshot.hasError
              ? _LoadError(
                  onRetry: () => setState(() {
                    _store = _restore();
                  }),
                )
              : const Center(child: CircularProgressIndicator()),
        );
      },
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home({
    super.key,
    required this.store,
    this.notifications,
    this.profile,
    this.session,
    this.accountApi,
    this.onAccount,
    this.demo = false,
  });

  final SavingsStore store;
  final ReminderNotifications? notifications;
  final AccountProfile? profile;
  final AccountSession? session;
  final AccountApi? accountApi;
  final Future<void> Function(BuildContext)? onAccount;
  final bool demo;

  @override
  State<_Home> createState() => _HomeState();
}

typedef _HomeBook = ({
  SavingsOverview overview,
  List<BudgetCategory> categories,
  List<SplitLine> split,
  Roundup? rounding,
  Map<int, String> activeNames,
});

class _HomeState extends State<_Home> {
  int _tab = 0;
  late Future<_HomeBook> _book = _readBook();
  StreamSubscription<void>? _reminderTaps;
  AppLifecycleListener? _lifecycle;
  BookSync? _bookSync;
  int _bookView = 0;
  bool _runningRules = false;
  late Future<int> _monthSavings = widget.store.readMonthSaved(
    widget.store.today,
  );

  @override
  void initState() {
    super.initState();
    if (widget.session case final session?) {
      final sync = BookSync(
        widget.store,
        widget.accountApi!,
        session,
        onDownloaded: () {
          if (!mounted) return;
          _bookView++;
          _refresh();
          unawaited(widget.notifications?.sync(null, session.user.id));
        },
      );
      _bookSync = sync;
      unawaited(sync.start().then((_) => _applyDueRules()));
    }
    if (widget.notifications case final notifications?) {
      _reminderTaps = notifications.taps.listen(
        (_) => unawaited(_openReminder()),
      );
      _lifecycle = AppLifecycleListener(
        onResume: () {
          _bookSync?.resume();
          unawaited(_resumeReminders());
          unawaited(_applyDueRules());
        },
        onPause: () => _bookSync?.pause(),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_resumeReminders());
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_applyDueRules());
    });
  }

  Future<void> _applyDueRules() async {
    if (!mounted || _runningRules) return;
    _runningRules = true;
    try {
      if (_bookSync case final sync?) {
        // A signed-in device requires a current server view for automatic postings.
        if (!sync.enabled) return;
        await sync.sync();
        if (!mounted || sync.value != BookStatus.synced) return;
      }
      var changed = false;
      for (final due in await widget.store.readDues()) {
        if (!mounted) return;
        if (due.recorded || !due.rule.automatic) continue;
        try {
          await widget.store.postPeriodic(due);
          changed = true;
        } on SavingsException {
          // The due stays visible for manual confirmation after funds are available.
        }
      }
      if (mounted && changed) _refresh();
    } catch (_) {
      // Automatic rules can be retried when the store becomes available.
    } finally {
      _runningRules = false;
    }
  }

  Future<void> _resumeReminders() async {
    await widget.notifications?.sync();
    if (mounted) await _openReminder();
  }

  Future<void> _openReminder() async {
    final id = await widget.notifications?.takeLaunch();
    if (!mounted || id == null) return;
    try {
      final overview = await widget.store.readOverview();
      if (!mounted) return;
      for (final jar in overview.jars) {
        if (jar.id == id &&
            !jar.archived &&
            jar.balance < jar.targetAmount &&
            jar.plan != null) {
          await _openJar(jar, fromReminder: true);
          return;
        }
      }
    } catch (_) {
      if (mounted) _notice(context, 'Không mở được hũ để góp.');
    }
  }

  @override
  void dispose() {
    _bookSync?.dispose();
    _lifecycle?.dispose();
    unawaited(_reminderTaps?.cancel());
    super.dispose();
  }

  Future<_HomeBook> _readBook() async {
    final overview = await widget.store.readOverview();
    final activeNames = {
      for (final jar in overview.jars)
        if (!jar.archived) jar.id: jar.name,
    };
    final categories = await widget.store.readBudgetCategories();
    final split = await widget.store.readSplitRules();
    final rounding = await widget.store.readRoundup();
    return (
      overview: overview,
      categories: categories,
      split: split.every((rule) => activeNames.containsKey(rule.jarId))
          ? split
          : const <SplitLine>[],
      rounding: rounding != null && activeNames.containsKey(rounding.jarId)
          ? rounding
          : null,
      activeNames: activeNames,
    );
  }

  void _refresh() {
    setState(() {
      _book = _readBook();
      _monthSavings = widget.store.readMonthSaved(widget.store.today);
    });
  }

  Future<void> _walletEntry({
    required bool spend,
    required int available,
    required int total,
    required _HomeBook book,
  }) async {
    final categories = spend ? book.categories : const <BudgetCategory>[];
    final split = book.split;
    final rounding = spend ? book.rounding : null;
    final names = book.activeNames;
    final saved = await showAmountSheet(
      context,
      title: spend ? 'Chi từ ví' : 'Nạp ví mô phỏng',
      action: spend ? 'Xác nhận chi' : 'Xác nhận nạp',
      details: 'Số dư ví ${formatVnd(available)}',
      postingDay: widget.store.today,
      noteLabel: spend
          ? 'Mục đích chi (không bắt buộc)'
          : 'Ghi chú (không bắt buộc)',
      categories: categories,
      optionLabel: spend
          ? (rounding == null ? null : 'Góp phần làm tròn vào hũ')
          : (split.isEmpty ? null : 'Áp dụng quy tắc chia tiền'),
      featurePreview: (amount, selected) {
        if (spend && amount > available) {
          return 'Có thể chi tối đa ${formatVnd(available)}. Nếu cần, hãy rút từ hũ về ví.';
        }
        final change = spend ? -amount : amount;
        final allocation = !spend && selected
            ? splitAllocation(amount, split)
            : const <int, int>{};
        final apportioned = allocation.values.fold<int>(
          0,
          (sum, value) => sum + value,
        );
        if (apportioned > amount) return 'Quy tắc chia vượt khoản nạp.';
        final round = selected && rounding != null
            ? roundedContribution(amount, rounding.unit)
            : 0;
        if (spend && amount + round > available) {
          return 'Ví không đủ cho phần làm tròn.';
        }
        return [
          'Ví sau khi ${spend ? 'chi' : 'nạp'} ${formatVnd(available + change - apportioned - round)}',
          'Tổng tiền sau giao dịch ${formatVnd(total + change)}',
          for (final part in allocation.entries)
            if (part.value > 0) '${names[part.key]} · ${formatVnd(part.value)}',
          if (round > 0)
            '${names[rounding!.jarId]} · ${formatVnd(round)} từ tiền làm tròn',
        ].join('\n');
      },
      onSubmit: (amount, requestId, note) => spend
          ? widget.store.spend(amount, requestId: requestId, note: note)
          : widget.store.deposit(amount, requestId: requestId, note: note),
      submitFeatures: (amount, requestId, note, category, enabled) {
        if (spend) {
          return widget.store.spendWithFeatures(
            amount,
            requestId,
            note,
            categoryId: category,
            rounding: enabled ? rounding : null,
          );
        }
        return enabled
            ? widget.store.depositAndSplit(
                amount,
                split,
                requestId: requestId,
                note: note,
              )
            : widget.store.deposit(amount, requestId: requestId, note: note);
      },
    );
    if (!mounted || !saved) return;
    _refresh();
    _notice(context, spend ? 'Đã ghi khoản chi.' : 'Đã nạp vào ví.');
  }

  Future<void> _openBudget() async {
    await showBudgetPage(context, widget.store);
    if (mounted) _refresh();
  }

  Future<void> _openRules() async {
    await showSavingsRules(context, widget.store);
    if (mounted) {
      _refresh();
      await _applyDueRules();
    }
  }

  Future<void> _openDemo() async {
    final path = 'demo_${newLedgerRequestId().replaceAll('=', '')}.db';
    final store = await SavingsStore.open(path: path);
    try {
      final today = store.today;
      await store.deposit(7000000, note: 'Tiền trong sổ trải nghiệm');
      final laptop = await store.createJar(
        'Laptop',
        6000000,
        initialContribution: 4000000,
        icon: JarIcon.laptop,
      );
      await store.createJar('Dự phòng', 3000000, initialContribution: 1000000);
      await store.savePlan(
        expected: await store.readPlanSnapshot(laptop),
        proposal: SavingsPlan(
          deadline: today.add(const Duration(days: 14)),
          weekday: today.weekday,
          amount: 500000,
        ),
      );
      final category = await store.saveBudgetCategory('Học tập');
      await store.saveBudgetLimit(category, today, 500000);
      await store.spendWithFeatures(
        350000,
        newLedgerRequestId(),
        'Mua sách',
        categoryId: category,
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => _Home(store: store, demo: true)),
      );
    } catch (_) {
      if (mounted) _notice(context, 'Không mở được sổ trải nghiệm.');
    } finally {
      await store.close();
      await deleteDatabase(path);
    }
  }

  Future<void> _createJar(int available) async {
    final id = await showNewJarSheet(context, widget.store, available);
    if (!mounted || id == null) return;
    try {
      final overview = await widget.store.readOverview();
      if (mounted) {
        await _openJar(overview.jars.singleWhere((jar) => jar.id == id));
      }
    } catch (_) {
      if (mounted) {
        _refresh();
        _notice(context, 'Đã tạo hũ. Hãy mở hũ từ danh sách.');
      }
    }
  }

  Future<void> _openJar(SavingsJar jar, {bool fromReminder = false}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _JarDetails(
          store: widget.store,
          jar: jar,
          notifications: widget.notifications,
          fromReminder: fromReminder,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _openLedger() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => LedgerPage(store: widget.store)),
    );
    if (mounted) _refresh();
  }

  void _openStatistics() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => StatisticsPage(store: widget.store, onChanged: _refresh),
    ),
  );

  Future<void> _openPlan(SavingsJar jar) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SavingsPlanPage(
          store: widget.store,
          jar: jar,
          notifications: widget.notifications,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _tab >= 2
        ? null
        : AppBar(
            leading: widget.demo
                ? IconButton(
                    tooltip: 'Thoát sổ mẫu',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  )
                : null,
            title: Text(
              widget.demo
                  ? 'Sổ trải nghiệm'
                  : (_tab == 0 ? 'Tổng quan' : 'Hũ tiết kiệm'),
            ),
            actions: [
              if (_bookSync case final sync?)
                ValueListenableBuilder<BookStatus>(
                  valueListenable: sync,
                  builder: (context, status, _) => IconButton(
                    tooltip: bookSyncLabel(status),
                    onPressed: () => showBookSync(context, sync),
                    icon: Icon(switch (status) {
                      BookStatus.conflict ||
                      BookStatus.rejected => Icons.sync_problem,
                      BookStatus.offline => Icons.cloud_off_outlined,
                      BookStatus.remote => Icons.cloud_download_outlined,
                      BookStatus.synced => Icons.cloud_done_outlined,
                      _ => Icons.cloud_sync_outlined,
                    }),
                  ),
                ),
              if (widget.onAccount case final open?)
                if (widget.profile == null)
                  TextButton.icon(
                    onPressed: () => open(context),
                    icon: const Icon(Icons.account_circle_outlined),
                    label: const Text('Đăng nhập'),
                  )
                else
                  IconButton(
                    onPressed: () => open(context),
                    tooltip: 'Tài khoản',
                    icon: const Icon(Icons.account_circle),
                  ),
            ],
          ),
    body: switch (_tab) {
      2 => LedgerPage(
        key: ValueKey(_bookView),
        store: widget.store,
        embedded: true,
        onChanged: _refresh,
      ),
      3 => StatisticsPage(
        key: ValueKey(_bookView),
        store: widget.store,
        embedded: true,
        onChanged: _refresh,
      ),
      _ => FutureBuilder<_HomeBook>(
        future: _book,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return _LoadError(onRetry: _refresh);
          final book = snapshot.data!;
          return _Content(
            children: _tab == 0 ? _wallet(book) : _jars(book.overview),
          );
        },
      ),
    },
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (index) => setState(() {
        _tab = index;
      }),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Tổng quan',
        ),
        NavigationDestination(
          icon: Icon(Icons.savings_outlined),
          label: 'Hũ tiết kiệm',
        ),
        NavigationDestination(
          icon: Icon(Icons.receipt_long_outlined),
          label: 'Giao dịch',
        ),
        NavigationDestination(
          icon: Icon(Icons.insights_outlined),
          label: 'Thống kê',
        ),
      ],
    ),
  );

  List<Widget> _wallet(_HomeBook book) {
    final theme = Theme.of(context);
    final overview = book.overview;
    final inJars = overview.jars.fold<int>(
      0,
      (total, jar) => total + jar.balance,
    );
    return [
      if (widget.profile case final user?)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('Chào ${user.name}', style: theme.textTheme.titleLarge),
        ),
      Container(
        decoration: BoxDecoration(
          color: const Color(0xFF075B53),
          borderRadius: BorderRadius.circular(24),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.account_balance_wallet_outlined,
                  color: Color(0xFFBCEADD),
                  size: 20,
                ),
                SizedBox(width: 8),
                Text(
                  'Ví mô phỏng',
                  style: TextStyle(
                    color: Color(0xFFBCEADD),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const Text('Số dư khả dụng', style: TextStyle(color: Colors.white)),
            const SizedBox(height: 4),
            Text(
              formatVnd(overview.walletBalance),
              key: const Key('wallet-balance'),
              style: theme.textTheme.headlineLarge!.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: _ink,
                  ),
                  onPressed: () => _walletEntry(
                    spend: false,
                    available: overview.walletBalance,
                    total: overview.walletBalance + inJars,
                    book: book,
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Nạp ví'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white),
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: () => _walletEntry(
                    spend: true,
                    available: overview.walletBalance,
                    total: overview.walletBalance + inJars,
                    book: book,
                  ),
                  icon: const Icon(Icons.remove),
                  label: const Text('Chi từ ví'),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _Panel(
        child: Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFE1F2ED),
              foregroundColor: _green,
              child: Icon(Icons.savings_outlined),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Đã tiết kiệm trong các hũ'),
                  const SizedBox(height: 2),
                  Text(formatVnd(inJars), style: theme.textTheme.titleLarge),
                  Text(
                    'Tổng tiền mô phỏng ${formatVnd(overview.walletBalance + inJars)}',
                  ),
                  FutureBuilder<int>(
                    future: _monthSavings,
                    builder: (context, snapshot) {
                      if (snapshot.data case final amount?) {
                        return Text(
                          'Tiết kiệm ròng tháng này: ${formatVnd(amount)}',
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      OverviewSections(
        jars: overview.jars,
        today: widget.store.today,
        onCreate: () => _createJar(overview.walletBalance),
        onOpenJar: _openJar,
        onOpenPlan: _openPlan,
      ),
      const SizedBox(height: 20),
      OutlinedButton.icon(
        onPressed: _openLedger,
        icon: const Icon(Icons.receipt_long_outlined),
        label: const Text('Giao dịch của ví'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _openStatistics,
        icon: const Icon(Icons.bar_chart_rounded),
        label: const Text('Phân bổ tiền'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _openBudget,
        icon: const Icon(Icons.pie_chart_outline),
        label: const Text('Ngân sách'),
      ),
      OutlinedButton.icon(
        onPressed: _openRules,
        icon: const Icon(Icons.repeat),
        label: const Text('Quy tắc tiết kiệm'),
      ),
      if (_bookSync case final sync?)
        OutlinedButton.icon(
          onPressed: () async {
            await showGroupJars(context, sync);
            if (mounted) _refresh();
          },
          icon: const Icon(Icons.groups_outlined),
          label: const Text('Hũ nhóm'),
        ),
      if (!widget.demo)
        TextButton.icon(
          onPressed: _openDemo,
          icon: const Icon(Icons.science_outlined),
          label: const Text('Thử sổ mẫu'),
        ),
    ];
  }

  List<Widget> _jars(SavingsOverview overview) {
    final active = overview.jars.where((jar) => !jar.archived);
    final archived = overview.jars.where((jar) => jar.archived);
    return [
      if (active.isEmpty)
        const _Panel(
          child: Column(
            children: [
              Icon(Icons.savings_outlined, color: _green, size: 38),
              SizedBox(height: 12),
              Text(
                'Chưa có hũ đang hoạt động. Tạo hũ để đặt mục tiêu và chọn lịch góp.',
              ),
            ],
          ),
        ),
      for (final jar in active) ...[
        _Panel(
          onTap: () => _openJar(jar),
          child: _JarCard(jar: jar),
        ),
        const SizedBox(height: 10),
      ],
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: () => _createJar(overview.walletBalance),
        label: const Text('Tạo hũ'),
        icon: const Icon(Icons.add),
      ),
      if (archived.isNotEmpty) ...[
        const SizedBox(height: 24),
        Text('Hũ đã lưu trữ', style: Theme.of(context).textTheme.titleLarge),
        Text(
          '${archived.length} hũ · Số dư ${formatVnd(archived.fold<int>(0, (sum, jar) => sum + jar.balance))}',
        ),
        const SizedBox(height: 12),
        for (final jar in archived) ...[
          _Panel(
            onTap: () => _openJar(jar),
            child: _JarCard(jar: jar),
          ),
          const SizedBox(height: 10),
        ],
      ],
    ];
  }
}

class _JarDetails extends StatefulWidget {
  const _JarDetails({
    required this.store,
    required this.jar,
    this.notifications,
    this.fromReminder = false,
  });

  final SavingsStore store;
  final SavingsJar jar;
  final ReminderNotifications? notifications;
  final bool fromReminder;

  @override
  State<_JarDetails> createState() => _JarDetailsState();
}

class _JarDetailsState extends State<_JarDetails> {
  late Future<SavingsOverview> _overview = widget.store.readOverview();
  late Future<List<LedgerEntry>> _recent = widget.store.readTransactions(
    jarId: widget.jar.id,
    limit: 3,
  );

  @override
  void initState() {
    super.initState();
    if (widget.fromReminder) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_contributeFromReminder()),
      );
    }
  }

  Future<void> _contributeFromReminder() async {
    try {
      final overview = await _overview;
      if (!mounted) return;
      final jar = overview.jars.singleWhere((jar) => jar.id == widget.jar.id);
      final plan = jar.plan;
      final remaining = jar.targetAmount - jar.balance;
      if (jar.archived || plan == null || remaining <= 0) return;
      await _transfer(
        jar,
        overview.walletBalance,
        withdraw: false,
        initialAmount: remaining < plan.amount ? remaining : plan.amount,
      );
    } catch (_) {
      if (mounted) _notice(context, 'Không mở được khoản góp.');
    }
  }

  void _refresh() {
    final overview = widget.store.readOverview();
    setState(() {
      _overview = overview;
      _recent = widget.store.readTransactions(jarId: widget.jar.id, limit: 3);
    });
  }

  Future<void> _transfer(
    SavingsJar jar,
    int available, {
    required bool withdraw,
    int? initialAmount,
  }) async {
    final saved = await showAmountSheet(
      context,
      title: withdraw ? 'Rút về ví' : 'Góp từ ví',
      action: withdraw ? 'Xác nhận rút' : 'Xác nhận góp',
      initialAmount: initialAmount,
      postingDay: widget.store.today,
      suggestedAmounts: [
        for (final value in [40000, 100000, 200000])
          if (value <= (withdraw ? jar.balance : available)) value,
      ],
      details: withdraw
          ? 'Hũ ${jar.name}\nCó thể rút ${formatVnd(jar.balance)}'
          : 'Hũ ${jar.name}\nCó thể góp từ ví ${formatVnd(available)}',
      preview: (amount) {
        final maximum = withdraw ? jar.balance : available;
        if (amount > maximum) {
          return 'Có thể ${withdraw ? 'rút' : 'góp'} tối đa ${formatVnd(maximum)}.';
        }
        final change = withdraw ? -amount : amount;
        final nextJar = jar.balance + change;
        final progress = (nextJar / jar.targetAmount).clamp(0, 1);
        return 'Ví sau giao dịch ${formatVnd(available - change)}\n'
            'Hũ sau giao dịch ${formatVnd(nextJar)} · ${(progress * 100).round()}% mục tiêu';
      },
      onSubmit: (amount, requestId, note) => withdraw
          ? widget.store.withdraw(
              jar.id,
              amount,
              requestId: requestId,
              note: note,
            )
          : widget.store.contribute(
              jar.id,
              amount,
              requestId: requestId,
              note: note,
            ),
    );
    if (!mounted || !saved) return;
    _refresh();
    _notice(context, withdraw ? 'Đã rút về ví.' : 'Đã góp vào hũ.');
  }

  Future<void> _editTarget(SavingsJar jar) async {
    final saved = await showTargetSheet(context, widget.store, jar);
    if (!mounted || !saved) return;
    _refresh();
    _notice(context, 'Đã cập nhật mục tiêu.');
  }

  Future<void> _changeArchived(SavingsJar jar) async {
    final archive = !jar.archived;
    final saved = await showActionDialog(
      context,
      title: archive ? 'Lưu trữ hũ này?' : 'Khôi phục hũ này?',
      details: archive
          ? 'Số dư ${formatVnd(jar.balance)} vẫn nằm trong tổng tiền mô phỏng. Bạn có thể góp hoặc rút sau khi khôi phục.'
          : 'Đưa ${jar.name} trở lại danh sách hũ đang hoạt động.',
      action: archive ? 'Xác nhận lưu trữ' : 'Xác nhận khôi phục',
      archive: archive,
      onConfirm: (reason, note) => widget.store.setJarArchived(
        jar.id,
        archived: archive,
        reason: reason,
        note: note,
      ),
    );
    if (!mounted || !saved) return;
    _refresh();
    _notice(context, archive ? 'Đã lưu trữ hũ.' : 'Đã khôi phục hũ.');
  }

  Future<void> _editAppearance(SavingsJar jar) async {
    final saved = await showJarAppearanceSheet(context, widget.store, jar);
    if (!mounted || !saved) return;
    _refresh();
    _notice(context, 'Đã cập nhật thông tin hũ.');
  }

  Future<void> _openLedger(SavingsJar jar) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LedgerPage(store: widget.store, jar: jar),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _openPlan(SavingsJar jar) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SavingsPlanPage(
          store: widget.store,
          jar: jar,
          notifications: widget.notifications,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: FutureBuilder<SavingsOverview>(
        future: _overview,
        builder: (context, snapshot) {
          final jar = snapshot.data?.jars
              .where((item) => item.id == widget.jar.id)
              .firstOrNull;
          return Text(
            jar?.name ?? widget.jar.name,
            overflow: TextOverflow.ellipsis,
          );
        },
      ),
    ),
    body: FutureBuilder<SavingsOverview>(
      future: _overview,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) return _LoadError(onRetry: _refresh);
        final overview = snapshot.data!;
        final jar = overview.jars.singleWhere((jar) => jar.id == widget.jar.id);
        final plan = jar.plan;
        final progress = plan == null
            ? null
            : calculatePlan(
                target: jar.targetAmount,
                balance: jar.balance,
                today: widget.store.today,
                plan: plan,
              );
        return _Content(
          children: [
            _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Đã tiết kiệm',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatVnd(jar.balance),
                    key: const Key('jar-balance'),
                    style: Theme.of(context).textTheme.headlineLarge!
                        .copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 14),
                  _JarProgress(jar: jar),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (!jar.archived &&
                progress != null &&
                progress.shortfall > 0) ...[
              PlanShortfall(progress: progress),
              const SizedBox(height: 16),
            ],
            _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Số dư ví khả dụng'),
                  const SizedBox(height: 2),
                  Text(
                    formatVnd(overview.walletBalance),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (!jar.archived &&
                      plan != null &&
                      progress != null &&
                      progress.remaining > overview.walletBalance &&
                      plan.amount > overview.walletBalance)
                    const Text('Ví chưa đủ để góp ngay theo mức của kỳ này.'),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (jar.archived) ...[
              const Text('Hũ đang lưu trữ'),
              Text(jar.archiveReason?.label ?? 'Chưa có lý do lưu trữ'),
              if (jar.archiveNote case final note?) Text(note),
              if (jar.archivedAt case final date?)
                Text(
                  'Ngày lưu trữ ${MaterialLocalizations.of(context).formatShortDate(date)}',
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => _changeArchived(jar),
                icon: const Icon(Icons.unarchive_outlined),
                label: const Text('Khôi phục hũ'),
              ),
            ] else ...[
              FilledButton.icon(
                onPressed: () =>
                    _transfer(jar, overview.walletBalance, withdraw: false),
                icon: const Icon(Icons.add),
                label: const Text('Góp từ ví'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    _transfer(jar, overview.walletBalance, withdraw: true),
                icon: const Icon(Icons.remove),
                label: const Text('Rút về ví'),
              ),
              OutlinedButton.icon(
                onPressed: () => _editTarget(jar),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Sửa mục tiêu'),
              ),
            ],
            OutlinedButton.icon(
              onPressed: () => _openLedger(jar),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Giao dịch của hũ'),
            ),
            if (!jar.archived || plan != null)
              OutlinedButton.icon(
                onPressed: () => _openPlan(jar),
                icon: const Icon(Icons.event_note_outlined),
                label: const Text('Kế hoạch góp'),
              ),
            if (!jar.archived) ...[
              TextButton.icon(
                onPressed: () => _editAppearance(jar),
                icon: const Icon(Icons.palette_outlined),
                label: const Text('Sửa tên và biểu tượng'),
              ),
              TextButton.icon(
                onPressed: () => _changeArchived(jar),
                icon: const Icon(Icons.archive_outlined),
                label: const Text('Lưu trữ hũ'),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Giao dịch gần đây',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            FutureBuilder<List<LedgerEntry>>(
              future: _recent,
              builder: (context, snapshot) {
                final entries = snapshot.data;
                if (entries == null) return const SizedBox.shrink();
                if (entries.isEmpty) return const Text('Hũ chưa có giao dịch.');
                final locale = MaterialLocalizations.of(context);
                return Column(
                  children: [
                    for (final entry in entries)
                      ListTile(
                        onTap: () => _openLedger(jar),
                        title: Text(
                          '${entry.kind.label} · ${formatVnd(entry.amount)}',
                        ),
                        subtitle: Text(locale.formatShortDate(entry.createdAt)),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    ),
  );
}

void _notice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _Content extends StatelessWidget {
  const _Content({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        children: children,
      ),
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: _border),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(18), child: child),
    ),
  );
}

class _JarCard extends StatelessWidget {
  const _JarCard({required this.jar});

  final SavingsJar jar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(jarIconData(jar.icon), color: jarColorValue(jar.color)),
            const SizedBox(width: 10),
            Expanded(child: Text(jar.name, style: theme.textTheme.titleMedium)),
            const Icon(Icons.chevron_right, color: _green),
          ],
        ),
        const SizedBox(height: 10),
        Text(formatVnd(jar.balance), style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        _JarProgress(jar: jar),
      ],
    );
  }
}

class _JarProgress extends StatelessWidget {
  const _JarProgress({required this.jar});

  final SavingsJar jar;

  @override
  Widget build(BuildContext context) {
    final progress = (jar.balance / jar.targetAmount)
        .clamp(0.0, 1.0)
        .toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(
          value: progress,
          borderRadius: BorderRadius.circular(10),
          minHeight: 7,
          backgroundColor: _border,
          semanticsLabel: 'Tiến độ tiết kiệm',
          semanticsValue: '${(progress * 100).round()}%',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 2,
          alignment: WrapAlignment.spaceBetween,
          children: [const Text('Mục tiêu'), Text(formatVnd(jar.targetAmount))],
        ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Không mở được dữ liệu tiết kiệm.'),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Thử lại')),
        ],
      ),
    ),
  );
}
