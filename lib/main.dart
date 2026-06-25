import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appState = await AppState.bootstrap();
  runApp(RetainBookApp(initialAppState: appState));
}

Route<dynamic> _buildAppRoute(RouteSettings settings) {
  return CupertinoPageRoute<void>(
    settings: settings,
    builder: (_) => _buildPageForRoute(settings.name),
  );
}

Widget _buildPageForRoute(String? routeName) {
  switch (routeName) {
    case '/screenshot/onboarding':
      return OnboardingPage(onEnter: () {});
    case '/screenshot/dashboard':
      return const AppShell(initialIndex: 0);
    case '/screenshot/calendar':
      return const AppShell(initialIndex: 1);
    case '/screenshot/customers':
      return const AppShell(initialIndex: 2);
    case '/screenshot/followup':
      return const AppShell(initialIndex: 3);
    case '/screenshot/settings':
      return const AppShell(initialIndex: 4);
    case '/screenshot/customer-detail':
      return const CustomerDetailPage(customerId: 'c1');
    case '/screenshot/new-appointment':
      return const NewAppointmentPage();
    case '/screenshot/followup-record':
      return const FollowUpRecordPage(taskId: 'f1');
    default:
      return const LaunchGate();
  }
}

class RetainBookApp extends StatefulWidget {
  const RetainBookApp({super.key, this.initialAppState});

  final AppState? initialAppState;

  @override
  State<RetainBookApp> createState() => _RetainBookAppState();
}

class _RetainBookAppState extends State<RetainBookApp> {
  late final AppState _appState;
  late final bool _ownsAppState;

  @override
  void initState() {
    super.initState();
    _ownsAppState = widget.initialAppState == null;
    _appState = widget.initialAppState ?? AppState.seeded();
  }

  @override
  void dispose() {
    if (_ownsAppState) {
      _appState.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      notifier: _appState,
      child: CupertinoApp(
        debugShowCheckedModeBanner: false,
        title: '留客本',
        theme: const CupertinoThemeData(
          primaryColor: AppPalette.coral,
          scaffoldBackgroundColor: AppPalette.ivory,
          barBackgroundColor: AppPalette.ivory,
          textTheme: CupertinoTextThemeData(primaryColor: AppPalette.ink),
        ),
        onGenerateRoute: _buildAppRoute,
      ),
    );
  }
}

class AppStateScope extends InheritedNotifier<AppState> {
  const AppStateScope({
    super.key,
    required super.notifier,
    required super.child,
  });

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found in context');
    return scope!.notifier!;
  }
}

class AppState extends ChangeNotifier {
  AppState._({
    required this.businessDate,
    required this.releaseInfo,
    required this.persistence,
    required this.notificationService,
    required this.services,
    required this.customers,
    required this.appointments,
    required this.followUps,
    required this.hasCompletedOnboarding,
    required this.notificationsEnabled,
    required this.isDemoData,
  });

  factory AppState.seeded({DateTime? businessDate}) {
    final referenceDate = _startOfDay(businessDate ?? DateTime.now());
    final services = _seedServices();
    final customers = _seedCustomers(referenceDate);
    return AppState._(
      businessDate: referenceDate,
      releaseInfo: const AppReleaseInfo.fallback(),
      persistence: const MemoryAppPersistence(),
      notificationService: const NoopNotificationService(),
      services: services,
      customers: customers,
      appointments: _seedAppointments(referenceDate, services, customers),
      followUps: _seedFollowUps(referenceDate, services, customers),
      hasCompletedOnboarding: false,
      notificationsEnabled: false,
      isDemoData: true,
    );
  }

  static Future<AppState> bootstrap() async {
    final referenceDate = _startOfDay(DateTime.now());
    final releaseInfo = await AppReleaseInfo.load();
    final persistence = await SharedPrefsAppPersistence.create();
    final notificationService = await LocalNotificationService.create();
    final snapshot = await persistence.read();
    final services = _seedServices();

    if (snapshot != null) {
      return AppState._(
        businessDate: referenceDate,
        releaseInfo: releaseInfo,
        persistence: persistence,
        notificationService: notificationService,
        services: services,
        customers: snapshot.customers,
        appointments: snapshot.appointments,
        followUps: snapshot.followUps,
        hasCompletedOnboarding: snapshot.hasCompletedOnboarding,
        notificationsEnabled: snapshot.notificationsEnabled,
        isDemoData: snapshot.isDemoData,
      );
    }

    final customers = _seedCustomers(referenceDate);
    return AppState._(
      businessDate: referenceDate,
      releaseInfo: releaseInfo,
      persistence: persistence,
      notificationService: notificationService,
      services: services,
      customers: customers,
      appointments: _seedAppointments(referenceDate, services, customers),
      followUps: _seedFollowUps(referenceDate, services, customers),
      hasCompletedOnboarding: false,
      notificationsEnabled: false,
      isDemoData: true,
    );
  }

  final DateTime businessDate;
  final AppReleaseInfo releaseInfo;
  final AppPersistence persistence;
  final AppNotificationService notificationService;
  final List<ServiceTemplate> services;
  final List<Customer> customers;
  final List<AppointmentEntry> appointments;
  final List<FollowUpTask> followUps;
  bool hasCompletedOnboarding;
  bool notificationsEnabled;
  bool isDemoData;

  Customer customerById(String id) =>
      customers.firstWhere((customer) => customer.id == id);

  ServiceTemplate serviceById(String id) =>
      services.firstWhere((service) => service.id == id);

  AppointmentEntry appointmentById(String id) =>
      appointments.firstWhere((appointment) => appointment.id == id);

  FollowUpTask taskById(String id) =>
      followUps.firstWhere((task) => task.id == id);

  List<AppointmentEntry> appointmentsForDay(DateTime day) {
    final result = appointments.where((item) => _isSameDay(item.startAt, day)).toList()
      ..sort((left, right) => left.startAt.compareTo(right.startAt));
    return result;
  }

  List<AppointmentEntry> get todayAppointments => appointmentsForDay(businessDate);

  List<AppointmentEntry> get activeAppointments {
    final result = appointments.where((item) => item.status != '已取消').toList()
      ..sort((left, right) => left.startAt.compareTo(right.startAt));
    return result;
  }

  int get todayArrivedCount =>
      todayAppointments.where((item) => item.status == '已到店').length;

  int get pendingFollowUpCount =>
      followUps.where((task) => task.status == '待联系').length;

  int get followUpNeedTrackCount =>
      followUps.where((task) => task.status == '待跟进').length;

  int get followUpBookedCount =>
      followUps.where((task) => task.status == '已预约').length;

  List<Customer> get highlightedCustomers {
    final highlightedIds = followUps
        .where((task) => task.status == '待联系' || task.status == '待跟进')
        .map((task) => task.customerId)
        .toSet();
    final result = customers
        .where((customer) => highlightedIds.contains(customer.id))
        .toList()
      ..sort((left, right) {
        final leftDate = left.nextVisitAt ?? left.lastVisitAt;
        final rightDate = right.nextVisitAt ?? right.lastVisitAt;
        return rightDate.compareTo(leftDate);
      });
    return result;
  }

  List<Customer> get recentCustomers {
    final result = [...customers]
      ..sort((left, right) {
        final leftDate = left.nextVisitAt ?? left.lastVisitAt;
        final rightDate = right.nextVisitAt ?? right.lastVisitAt;
        return rightDate.compareTo(leftDate);
      });
    return result;
  }

  List<Customer> get expiringCustomers {
    final result = customers
        .where((customer) {
          final days = customer.expireAt.difference(businessDate).inDays;
          return days >= 0 && days <= 7;
        })
        .toList()
      ..sort((left, right) => left.expireAt.compareTo(right.expireAt));
    return result;
  }

  List<FollowUpTask> get visibleFollowUps {
    final result = [...followUps]
      ..sort((left, right) {
        final leftRank = _followUpStatusRank(left.status);
        final rightRank = _followUpStatusRank(right.status);
        if (leftRank != rightRank) {
          return leftRank.compareTo(rightRank);
        }
        return left.dueAt.compareTo(right.dueAt);
      });
    return result;
  }

  List<OpenSlot> get openSlots {
    final day = businessDate;
    final schedule = todayAppointments.where((item) => item.status != '已取消').toList()
      ..sort((left, right) => left.startAt.compareTo(right.startAt));
    final openings = <OpenSlot>[];
    var cursor = _atDay(day, 9, 0);
    final close = _atDay(day, 21, 0);

    for (final item in schedule) {
      if (item.startAt.isAfter(cursor)) {
        openings.add(OpenSlot(startAt: cursor, endAt: item.startAt));
      }
      if (item.endAt.isAfter(cursor)) {
        cursor = item.endAt;
      }
    }

    if (close.isAfter(cursor)) {
      openings.add(OpenSlot(startAt: cursor, endAt: close));
    }

    return openings.where((slot) => slot.durationMinutes >= 30).toList();
  }

  List<ConflictEntry> get conflicts {
    final schedule = todayAppointments.where((item) => item.status != '已取消').toList()
      ..sort((left, right) => left.startAt.compareTo(right.startAt));
    final result = <ConflictEntry>[];
    for (var index = 0; index < schedule.length - 1; index++) {
      final current = schedule[index];
      final next = schedule[index + 1];
      if (current.endAt.isAfter(next.startAt)) {
        result.add(ConflictEntry(current: current, next: next));
      }
    }
    return result;
  }

  String get topFollowUpScript {
    final prioritized = visibleFollowUps.where((task) => task.status != '已预约');
    if (prioritized.isNotEmpty) {
      return prioritized.first.script;
    }
    return '今天没有待处理回访，继续保持。';
  }

  List<DayMarker> get weekMarkers {
    final start = businessDate.subtract(
      Duration(days: businessDate.weekday - DateTime.monday),
    );
    return List.generate(7, (index) {
      final date = start.add(Duration(days: index));
      return DayMarker(
        weekday: _weekdayLabel(date.weekday),
        day: '${date.day}',
        selected: _isSameDay(date, businessDate),
      );
    });
  }

  List<DateTime> suggestedSlotsFor(ServiceTemplate service) {
    final slots = <DateTime>[];
    for (final slot in openSlots) {
      if (slot.durationMinutes >= service.durationMinutes) {
        slots.add(slot.startAt);
      }
    }
    for (var offset = 1; offset <= 3 && slots.length < 6; offset++) {
      final date = businessDate.add(Duration(days: offset));
      slots.addAll([
        _atDay(date, 10, 30),
        _atDay(date, 14, 0),
        _atDay(date, 18, 0),
      ]);
    }
    final unique = <DateTime>[];
    for (final slot in slots) {
      if (!unique.any((candidate) => _isSameMinute(candidate, slot))) {
        unique.add(slot);
      }
    }
    return unique.take(6).toList();
  }

  bool hasConflict({
    required DateTime startAt,
    required int durationMinutes,
    String? excludingAppointmentId,
  }) {
    final endAt = startAt.add(Duration(minutes: durationMinutes));
    return appointmentsForDay(startAt).any((item) {
      if (item.status == '已取消') {
        return false;
      }
      if (excludingAppointmentId != null && item.id == excludingAppointmentId) {
        return false;
      }
      return startAt.isBefore(item.endAt) && endAt.isAfter(item.startAt);
    });
  }

  void completeOnboarding() {
    hasCompletedOnboarding = true;
    _emit();
  }

  String addCustomer({
    required String name,
    required String phone,
    required String wechatNote,
    required String notes,
    required List<String> tags,
    required String packageName,
    required String remainingCount,
    required String balance,
  }) {
    final customer = Customer(
      id: _nextId('c', customers.map((item) => item.id)),
      name: name,
      phone: phone,
      wechatNote: wechatNote.isEmpty ? '微信备注：未填写' : wechatNote,
      packageStatus: '新客户',
      packageName: packageName.isEmpty ? '未设置次卡/储值' : packageName,
      remainingCount: remainingCount.isEmpty ? '未记录' : remainingCount,
      balance: balance.isEmpty ? '¥0' : balance,
      expireAt: businessDate.add(const Duration(days: 30)),
      lastVisitAt: businessDate,
      nextVisitAt: null,
      notes: notes.isEmpty ? '暂无特殊偏好与注意事项。' : notes,
      tags: tags.isEmpty ? ['新客户'] : tags,
      recentVisits: <VisitRecord>[],
      lastAction: '已创建客户档案',
    );
    customers.insert(0, customer);
    isDemoData = false;
    _emit();
    return customer.id;
  }

  void updateCustomer({
    required String customerId,
    required String name,
    required String phone,
    required String wechatNote,
    required String notes,
    required List<String> tags,
    required String packageName,
    required String remainingCount,
    required String balance,
    DateTime? expireAt,
  }) {
    final customer = customerById(customerId);
    final previousName = customer.name;
    customer.name = name;
    customer.phone = phone;
    customer.wechatNote = wechatNote.isEmpty ? '微信备注：未填写' : wechatNote;
    customer.notes = notes.isEmpty ? '暂无特殊偏好与注意事项。' : notes;
    customer.tags
      ..clear()
      ..addAll(tags.isEmpty ? const ['老客户'] : tags);
    customer.packageName = packageName.isEmpty ? '未设置次卡/储值' : packageName;
    customer.remainingCount = remainingCount.isEmpty ? '未记录' : remainingCount;
    customer.balance = balance.isEmpty ? '¥0' : balance;
    if (expireAt != null) {
      customer.expireAt = expireAt;
    }
    customer.lastAction = previousName == name ? '已更新客户档案' : '客户名称已更新';

    for (final appointment in appointments) {
      if (appointment.customerId == customerId) {
        appointment.customerName = name;
      }
    }
    for (final task in followUps) {
      if (task.customerId == customerId) {
        task.customerName = name;
        task.script = _buildFollowUpScript(customer, serviceById(task.serviceId));
      }
    }

    isDemoData = false;
    _emit();
  }

  void addAppointment({
    required String customerId,
    required String serviceId,
    required DateTime startAt,
    required String staffName,
    required String note,
    String? fromFollowUpTaskId,
  }) {
    final customer = customerById(customerId);
    final service = serviceById(serviceId);
    appointments.add(
      AppointmentEntry(
        id: _nextId('a', appointments.map((item) => item.id)),
        customerId: customerId,
        customerName: customer.name,
        serviceId: serviceId,
        serviceName: service.name,
        colorValue: service.highlightColor.toARGB32(),
        staffName: staffName,
        startAt: startAt,
        durationMinutes: service.durationMinutes,
        status: '待到店',
        note: note,
      ),
    );
    customer.nextVisitAt = _nextUpcomingForCustomer(customerId);
    customer.packageStatus = fromFollowUpTaskId == null ? '已预约' : '已预约回店';
    customer.lastAction = fromFollowUpTaskId == null ? '新建预约成功' : '回访转预约';

    if (fromFollowUpTaskId case final String taskId) {
      final task = taskById(taskId);
      task.status = '已预约';
      task.reason = '已从回访任务转成预约，等待客户到店。';
      task.lastNote = note.isEmpty ? '已直接生成预约。' : note;
      task.colorValue = AppPalette.jade.toARGB32();
    }

    appointments.sort((left, right) => left.startAt.compareTo(right.startAt));
    isDemoData = false;
    _emit();
  }

  void markAppointmentArrived(
    String appointmentId, {
    String? amount,
    int packageDeductCount = 0,
    double storedValueDeduct = 0,
    String note = '',
  }) {
    final appointment = appointmentById(appointmentId);
    if (appointment.status == '已到店') {
      return;
    }

    final customer = customerById(appointment.customerId);
    final service = serviceById(appointment.serviceId);
    final actualAmount = amount == null || amount.trim().isEmpty
        ? service.priceLabel
        : amount.trim();
    final normalizedStoredValueDeduct =
        storedValueDeduct.isNegative ? 0.0 : storedValueDeduct;
    appointment.status = '已到店';
    customer.lastVisitAt = appointment.startAt;
    customer.nextVisitAt = _nextUpcomingForCustomer(customer.id);
    customer.packageStatus = '已到店';
    customer.lastAction = '已完成 ${service.name}';
    _applyPackageDeduction(customer, packageDeductCount);
    _applyStoredValueDeduction(customer, normalizedStoredValueDeduct);
    customer.recentVisits.insert(
      0,
      VisitRecord(
        dateAt: appointment.startAt,
        amount: actualAmount,
        summary: _buildVisitSummary(
          serviceName: service.name,
          revisitDays: service.revisitDays,
          appointmentNote: appointment.note,
          visitNote: note,
          packageDeductCount: packageDeductCount,
          storedValueDeduct: normalizedStoredValueDeduct,
        ),
      ),
    );

    final dueAt = _startOfDay(appointment.startAt).add(
      Duration(days: service.revisitDays),
    );
    final existingIndex = followUps.indexWhere(
      (task) =>
          task.customerId == customer.id &&
          task.serviceId == service.id &&
          task.status != '已预约' &&
          task.dueAt.isAfter(appointment.startAt.subtract(const Duration(days: 1))),
    );

    if (existingIndex >= 0) {
      final task = followUps[existingIndex];
      task.customerName = customer.name;
      task.serviceName = service.name;
      task.dueAt = dueAt;
      task.status = '待联系';
      task.reason = '本次到店已完成，按项目周期自动生成新的回访提醒。';
      task.script = _buildFollowUpScript(customer, service);
      task.lastNote = '';
      task.colorValue = AppPalette.coral.toARGB32();
    } else {
      followUps.add(
        FollowUpTask(
          id: _nextId('f', followUps.map((item) => item.id)),
          customerId: customer.id,
          customerName: customer.name,
          serviceId: service.id,
          serviceName: service.name,
          dueAt: dueAt,
          status: '待联系',
          reason: '本次到店已完成，按项目周期自动生成新的回访提醒。',
          script: _buildFollowUpScript(customer, service),
          colorValue: AppPalette.coral.toARGB32(),
          lastNote: '',
        ),
      );
    }

    followUps.sort((left, right) => left.dueAt.compareTo(right.dueAt));
    isDemoData = false;
    _emit();
  }

  void cancelAppointment(String appointmentId) {
    final appointment = appointmentById(appointmentId);
    if (appointment.status == '已取消') {
      return;
    }

    appointment.status = '已取消';
    final customer = customerById(appointment.customerId);
    customer.nextVisitAt = _nextUpcomingForCustomer(customer.id);
    customer.packageStatus = '待改约';
    customer.lastAction = '预约已取消，等待重新安排';
    isDemoData = false;
    _emit();
  }

  void updateFollowUpStatus(
    String taskId,
    String status, {
    String note = '',
  }) {
    final task = taskById(taskId);
    task.status = status;
    task.lastNote = note.isEmpty ? task.lastNote : note;
    task.reason = switch (status) {
      '已联系' => '客户已收到提醒，等待她确认具体档期。',
      '待跟进' => '已沟通但未定时间，需要继续跟进。',
      '已预约' => '客户已确认档期，等待到店。',
      _ => task.reason,
    };
    task.colorValue = _followUpTintFor(status).toARGB32();

    final customer = customerById(task.customerId);
    customer.packageStatus = status;
    customer.lastAction = note.isEmpty ? status : note;
    isDemoData = false;
    _emit();
  }

  Future<bool> setNotificationsEnabled(bool enabled) async {
    if (!enabled) {
      notificationsEnabled = false;
      _emit();
      return true;
    }

    final granted = await notificationService.requestPermission();
    notificationsEnabled = granted;
    _emit();
    return granted;
  }

  void resetDemoData() {
    final seededCustomers = _seedCustomers(businessDate);
    customers
      ..clear()
      ..addAll(seededCustomers);
    appointments
      ..clear()
      ..addAll(_seedAppointments(businessDate, services, seededCustomers));
    followUps
      ..clear()
      ..addAll(_seedFollowUps(businessDate, services, seededCustomers));
    hasCompletedOnboarding = true;
    isDemoData = true;
    _emit();
  }

  void clearAllData() {
    customers.clear();
    appointments.clear();
    followUps.clear();
    isDemoData = false;
    _emit();
  }

  AppSnapshot toSnapshot() {
    return AppSnapshot(
      hasCompletedOnboarding: hasCompletedOnboarding,
      notificationsEnabled: notificationsEnabled,
      isDemoData: isDemoData,
      customers: customers,
      appointments: appointments,
      followUps: followUps,
    );
  }

  DateTime? _nextUpcomingForCustomer(String customerId) {
    final candidates = appointments
        .where(
          (item) =>
              item.customerId == customerId &&
              item.status == '待到店' &&
              item.startAt.isAfter(businessDate.subtract(const Duration(minutes: 1))),
        )
        .toList()
      ..sort((left, right) => left.startAt.compareTo(right.startAt));
    if (candidates.isEmpty) {
      return null;
    }
    return candidates.first.startAt;
  }

  void _emit() {
    notifyListeners();
    unawaited(_saveAndSync());
  }

  Future<void> _saveAndSync() async {
    await persistence.write(toSnapshot());
    await notificationService.sync(
      enabled: notificationsEnabled,
      appointments: appointments,
      followUps: followUps,
      customers: customers,
    );
  }

  void _applyPackageDeduction(Customer customer, int packageDeductCount) {
    if (packageDeductCount <= 0) {
      return;
    }
    final remaining = _parseLeadingInt(customer.remainingCount);
    if (remaining == null) {
      customer.remainingCount = '本次扣 $packageDeductCount 次';
      return;
    }
    final next = (remaining - packageDeductCount).clamp(0, 9999);
    customer.remainingCount = '余 $next 次';
  }

  void _applyStoredValueDeduction(Customer customer, double storedValueDeduct) {
    if (storedValueDeduct <= 0) {
      return;
    }
    final balance = _parseCurrencyValue(customer.balance);
    if (balance == null) {
      customer.balance = '本次扣 ${_formatCurrency(storedValueDeduct)}';
      return;
    }
    final next = balance - storedValueDeduct;
    customer.balance = _formatCurrency(next < 0 ? 0.0 : next);
  }
}

class LaunchGate extends StatelessWidget {
  const LaunchGate({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    return state.hasCompletedOnboarding
        ? const AppShell()
        : OnboardingPage(onEnter: state.completeOnboarding);
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late final CupertinoTabController _controller;

  @override
  void initState() {
    super.initState();
    _controller = CupertinoTabController(initialIndex: widget.initialIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoTabScaffold(
      controller: _controller,
      tabBar: CupertinoTabBar(
        activeColor: AppPalette.coral,
        inactiveColor: AppPalette.softInk,
        border: const Border(top: BorderSide(color: AppPalette.line)),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.house_alt),
            label: '首页',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.calendar),
            label: '预约',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.person_2),
            label: '客户',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.bell),
            label: '回访',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.settings),
            label: '设置',
          ),
        ],
      ),
      tabBuilder: (context, index) {
        return CupertinoTabView(
          builder: (context) {
            switch (index) {
              case 0:
                return const DashboardPage();
              case 1:
                return const CalendarPage();
              case 2:
                return const CustomersPage();
              case 3:
                return const FollowUpPage();
              default:
                return const SettingsPage();
            }
          },
        );
      },
    );
  }
}

class OnboardingPage extends StatelessWidget {
  const OnboardingPage({super.key, required this.onEnter});

  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppPalette.roseMist, AppPalette.ivory],
          ),
        ),
        child: Stack(
          children: [
            const Positioned(
              top: -40,
              right: -30,
              child: AmbientOrb(
                size: 180,
                colors: [AppPalette.peach, AppPalette.coral],
              ),
            ),
            const Positioned(
              left: -50,
              top: 180,
              child: AmbientOrb(
                size: 160,
                colors: [AppPalette.blush, AppPalette.peach],
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 16),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(28),
                                child: BackdropFilter(
                                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                                  child: Container(
                                    padding: const EdgeInsets.all(22),
                                    decoration: BoxDecoration(
                                      color: CupertinoColors.white.withValues(alpha: 0.62),
                                      borderRadius: BorderRadius.circular(28),
                                      border: Border.all(color: AppPalette.line),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 68,
                                          height: 68,
                                          decoration: BoxDecoration(
                                            color: AppPalette.ivory,
                                            borderRadius: BorderRadius.circular(22),
                                          ),
                                          padding: const EdgeInsets.all(10),
                                          child: Image.asset(
                                            'assets/icon/app-icon-preview-512.png',
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                        const SizedBox(width: 16),
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '留客本',
                                                style: TextStyle(
                                                  fontSize: 28,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppPalette.ink,
                                                ),
                                              ),
                                              SizedBox(height: 4),
                                              Text(
                                                '预约排班 · 到店记录 · 次卡回访',
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  color: AppPalette.softInk,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 28),
                              const Text(
                                '给小工作室用的经营本',
                                style: TextStyle(
                                  fontSize: 40,
                                  height: 1.08,
                                  fontWeight: FontWeight.w700,
                                  color: AppPalette.ink,
                                ),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                '现在不只是静态原型。进入后可以新增客户、落预约、记录到店、生成回访提醒，数据会保存在本机并支持系统通知。',
                                style: TextStyle(
                                  fontSize: 17,
                                  height: 1.45,
                                  color: AppPalette.softInk,
                                ),
                              ),
                              const SizedBox(height: 28),
                              const FeaturePoster(
                                title: '当前已打通',
                                items: [
                                  '新增客户后可直接发起预约，信息会写入客户档案',
                                  '到店记录会自动沉淀最近消费，并生成新的回访任务',
                                  '预约、回访、到期提醒支持本地通知与重启后保留',
                                ],
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: AppPalette.ink,
                                    borderRadius: BorderRadius.circular(28),
                                  ),
                                  child: const Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '适合 1-5 人美业工作室',
                                              style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w600,
                                                color: CupertinoColors.white,
                                              ),
                                            ),
                                            SizedBox(height: 4),
                                            Text(
                                              '美甲、美睫、纹绣、皮肤管理都能直接套用',
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: AppPalette.warmWhite,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        CupertinoIcons.sparkles,
                                        color: AppPalette.peach,
                                        size: 28,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                SizedBox(
                                  width: double.infinity,
                                  child: CupertinoButton.filled(
                                    key: const ValueKey('enter-app'),
                                    borderRadius: BorderRadius.circular(18),
                                    padding: const EdgeInsets.symmetric(vertical: 18),
                                    onPressed: onEnter,
                                    child: const Text(
                                      '进入留客本',
                                      style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    return AppBackground(
      child: CustomScrollView(
        slivers: [
          const CupertinoSliverNavigationBar(
            largeTitle: Text('今日经营'),
            border: null,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                DashboardHero(state: state),
                const SizedBox(height: 26),
                SectionHeader(
                  title: '今日安排',
                  trailing: CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () {
                      Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                          builder: (_) => const CalendarPage(),
                        ),
                      );
                    },
                    child: const Text('看日历'),
                  ),
                ),
                const SizedBox(height: 14),
                if (state.todayAppointments.isEmpty)
                  const EmptyStateCard(
                    title: '今天还没有预约',
                    message: '可以先从空档发起新预约，或者去客户页创建第一位客户。',
                  )
                else
                  ...state.todayAppointments.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AppointmentTile(
                        item: item,
                        onTap: () {
                          Navigator.of(context).push(
                            CupertinoPageRoute<void>(
                              builder: (_) => AppointmentDetailPage(
                                appointmentId: item.id,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
                const SectionHeader(title: '即将到期'),
                const SizedBox(height: 14),
                if (state.expiringCustomers.isEmpty)
                  const EmptyStateCard(
                    title: '最近没有卡项到期',
                    message: '有新客户储值或次卡临近到期时，这里会自动出现提醒。',
                  )
                else
                  ...state.expiringCustomers.map(
                    (customer) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ExpiringCardTile(customer: customer),
                    ),
                  ),
                const SizedBox(height: 18),
                const SectionHeader(title: '空档时段'),
                const SizedBox(height: 14),
                if (state.customers.isEmpty)
                  const EmptyStateCard(
                    title: '先建客户再排班',
                    message: '客户档案为空时，系统不会生成可用预约闭环。',
                  )
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: state.openSlots.isEmpty
                        ? [
                            const OpenSlotPill(
                              label: '今日已满',
                              onTap: null,
                            ),
                          ]
                        : state.openSlots
                            .map(
                              (slot) => OpenSlotPill(
                                label: slot.label,
                                onTap: () {
                                  Navigator.of(context).push(
                                    CupertinoPageRoute<void>(
                                      builder: (_) => NewAppointmentPage(
                                        presetStartAt: slot.startAt,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            )
                            .toList(),
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class CalendarPage extends StatelessWidget {
  const CalendarPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    return AppBackground(
      child: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('预约日历'),
            border: null,
            trailing: CupertinoButton(
              key: const ValueKey('open-add-appointment'),
              padding: EdgeInsets.zero,
              onPressed: () {
                Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => const NewAppointmentPage(),
                  ),
                );
              },
              child: const Icon(CupertinoIcons.add_circled_solid, size: 28),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: const Row(
                    children: [
                      Expanded(
                        child: SegmentCapsule(label: '日视图', selected: true),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: SegmentCapsule(label: '周视图', selected: false),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                ScheduleBoard(
                  markers: state.weekMarkers,
                  appointments: state.todayAppointments,
                  onTap: (item) {
                    Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => AppointmentDetailPage(
                          appointmentId: item.id,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 18),
                if (state.conflicts.isNotEmpty)
                  ConflictBanner(conflict: state.conflicts.first)
                else
                  const InfoBanner(
                    title: '排班正常',
                    message: '当前没有时间冲突，新增预约后会自动重新计算空档和风险。',
                    icon: CupertinoIcons.check_mark_circled_solid,
                    tint: AppPalette.jade,
                    background: AppPalette.roseMist,
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final query = _query.trim();
    final customers = state.recentCustomers.where((customer) {
      if (query.isEmpty) {
        return true;
      }
      return customer.name.contains(query) ||
          customer.wechatNote.contains(query) ||
          customer.phone.contains(query);
    }).toList();
    final highlightedIds = state.highlightedCustomers.map((item) => item.id).toSet();

    return AppBackground(
      child: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('客户'),
            border: null,
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () {
                Navigator.of(context).push(
                  CupertinoPageRoute<String>(
                    builder: (_) => const NewCustomerPage(),
                  ),
                );
              },
              child: const Icon(CupertinoIcons.add_circled_solid, size: 28),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                CupertinoSearchTextField(
                  placeholder: '搜索姓名、微信备注、手机号',
                  backgroundColor: CupertinoColors.white,
                  borderRadius: BorderRadius.circular(16),
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: 18),
                const FeaturePoster(
                  title: '客户都在一处',
                  items: [
                    '偏好、备注、生日、联系方式集中保存',
                    '下次预约和最近动作会随着操作实时变化',
                    '次卡、储值、回访状态不再分散在微信和表格',
                  ],
                ),
                const SizedBox(height: 24),
                const SectionHeader(title: '客户列表'),
                const SizedBox(height: 14),
                if (customers.isEmpty)
                  const EmptyStateCard(
                    title: '还没有客户',
                    message: '先创建客户档案，再开始排预约和跟回访。',
                  )
                else
                  ...customers.map(
                    (customer) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: CustomerTile(
                        customer: customer,
                        highlight: highlightedIds.contains(customer.id),
                        onTap: () {
                          Navigator.of(context).push(
                            CupertinoPageRoute<void>(
                              builder: (_) => CustomerDetailPage(
                                customerId: customer.id,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class FollowUpPage extends StatelessWidget {
  const FollowUpPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    return AppBackground(
      child: CustomScrollView(
        slivers: [
          const CupertinoSliverNavigationBar(
            largeTitle: Text('回访'),
            border: null,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppPalette.coral, AppPalette.peach],
                    ),
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '今天待回访 ${state.pendingFollowUpCount + state.followUpNeedTrackCount} 人',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: CupertinoColors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '先处理 ${state.pendingFollowUpCount} 位待联系客户，再看 ${state.followUpNeedTrackCount} 位待跟进客户。',
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.45,
                          color: AppPalette.warmWhite,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          StatBadge(
                            label: '待联系',
                            value: '${state.pendingFollowUpCount}',
                          ),
                          const SizedBox(width: 10),
                          StatBadge(
                            label: '待跟进',
                            value: '${state.followUpNeedTrackCount}',
                          ),
                          const SizedBox(width: 10),
                          StatBadge(
                            label: '已预约',
                            value: '${state.followUpBookedCount}',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const SectionHeader(title: '任务列表'),
                const SizedBox(height: 14),
                if (state.visibleFollowUps.isEmpty)
                  const EmptyStateCard(
                    title: '暂无回访任务',
                    message: '当预约完成到店后，系统会按项目周期自动生成新的回访提醒。',
                  )
                else
                  ...state.visibleFollowUps.map(
                    (task) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: FollowUpTile(
                        task: task,
                        onTap: () {
                          Navigator.of(context).push(
                            CupertinoPageRoute<void>(
                              builder: (_) => FollowUpRecordPage(taskId: task.id),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  var _switchBusy = false;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final versionLabel =
        '${state.releaseInfo.version} (${state.releaseInfo.buildNumber})';

    return AppBackground(
      child: CustomScrollView(
        slivers: [
          const CupertinoSliverNavigationBar(
            largeTitle: Text('设置'),
            border: null,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppPalette.blush, CupertinoColors.white],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: AppPalette.ivory,
                          borderRadius: BorderRadius.circular(28),
                        ),
                        padding: const EdgeInsets.all(14),
                        child: Image.asset(
                          'assets/icon/app-icon-preview-512.png',
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.releaseInfo.appName,
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '版本 $versionLabel',
                              style: const TextStyle(
                                fontSize: 15,
                                height: 1.45,
                                color: AppPalette.softInk,
                              ),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              '管理预约、回访和客户资料',
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.45,
                                color: AppPalette.softInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader(title: '数据概览'),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: SettingsStatCard(
                              label: '客户',
                              value: '${state.customers.length}',
                              icon: CupertinoIcons.person_2_fill,
                              tint: AppPalette.coral,
                              background: AppPalette.roseMist,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SettingsStatCard(
                              label: '预约',
                              value: '${state.appointments.length}',
                              icon: CupertinoIcons.calendar_today,
                              tint: AppPalette.gold,
                              background: AppPalette.ivory,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SettingsStatCard(
                              label: '回访',
                              value: '${state.followUps.length}',
                              icon: CupertinoIcons.chat_bubble_2_fill,
                              tint: AppPalette.jade,
                              background: AppPalette.roseMist,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const SettingsInfoCard(
                        icon: CupertinoIcons.lock_shield_fill,
                        title: '数据存储',
                        message: '当前数据保存在本机，重启 App 后会继续保留。',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader(title: '提醒与数据'),
                      const SizedBox(height: 16),
                      SettingsActionTile(
                        icon: CupertinoIcons.bell_fill,
                        iconTint: AppPalette.coral,
                        iconBackground: AppPalette.roseMist,
                        title: '通知提醒',
                        subtitle: '预约前、回访到期、卡项到期前自动提醒',
                        trailing: CupertinoSwitch(
                          value: state.notificationsEnabled,
                          onChanged: _switchBusy
                              ? null
                              : (value) async {
                                  final navigator = Navigator.of(context);
                                  setState(() => _switchBusy = true);
                                  final granted =
                                      await state.setNotificationsEnabled(value);
                                  if (!mounted) {
                                    return;
                                  }
                                  setState(() => _switchBusy = false);
                                  if (value && !granted) {
                                    await showInfoDialog(
                                      navigator.context,
                                      title: '未获得通知权限',
                                      message: '请在系统设置中允许通知，才能收到预约与回访提醒。',
                                    );
                                  }
                                },
                        ),
                      ),
                      const SizedBox(height: 14),
                      SettingsActionTile(
                        icon: CupertinoIcons.delete_solid,
                        iconTint: AppPalette.coral,
                        iconBackground: AppPalette.alertMist,
                        title: '清空所有数据',
                        subtitle: '保留服务模板，删除客户、预约、回访记录',
                        trailing: const Icon(
                          CupertinoIcons.chevron_forward,
                          size: 18,
                          color: AppPalette.softInk,
                        ),
                        onTap: () async {
                          final confirmed = await showConfirmDialog(
                            context,
                            title: '清空所有数据',
                            message: '这个操作不可撤销。',
                            confirmLabel: '清空',
                            destructive: true,
                          );
                          if (confirmed) {
                            state.clearAllData();
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class CustomerDetailPage extends StatelessWidget {
  const CustomerDetailPage({super.key, required this.customerId});

  final String customerId;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final customer = state.customerById(customerId);
    return AppBackground(
      child: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: Text(customer.name),
            previousPageTitle: '客户',
            border: null,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => NewCustomerPage(customerId: customer.id),
                      ),
                    );
                  },
                  child: const Icon(CupertinoIcons.pencil, size: 22),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => NewAppointmentPage(customerId: customer.id),
                      ),
                    );
                  },
                  child: const Icon(CupertinoIcons.add_circled, size: 26),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppPalette.blush, CupertinoColors.white],
                    ),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              customer.wechatNote,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.ink,
                              ),
                            ),
                          ),
                          StatusLozenge(
                            label: customer.packageStatus,
                            backgroundColor: AppPalette.alertMist,
                            foregroundColor: AppPalette.coral,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '最近到店 ${formatMonthDay(customer.lastVisitAt)} · 下次预约 ${formatVisitLabel(customer.nextVisitAt, reference: state.businessDate)}',
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppPalette.softInk,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '最近动作：${customer.lastAction}',
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppPalette.softInk,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: customer.tags
                            .map(
                              (tag) => StatusLozenge(
                                label: tag,
                                backgroundColor: AppPalette.roseMist,
                                foregroundColor: AppPalette.ink,
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const SectionHeader(title: '次卡与储值'),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    children: [
                      DetailRow(label: '项目', value: customer.packageName),
                      const SizedBox(height: 12),
                      DetailRow(label: '剩余次数', value: customer.remainingCount),
                      const SizedBox(height: 12),
                      DetailRow(label: '储值余额', value: customer.balance),
                      const SizedBox(height: 12),
                      DetailRow(
                        label: '到期日',
                        value:
                            '${formatYmd(customer.expireAt)} · ${describeExpire(customer.expireAt, state.businessDate)}',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const SectionHeader(title: '偏好与注意事项'),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Text(
                    customer.notes,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: AppPalette.softInk,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                SectionHeader(
                  title: '最近记录',
                  trailing: CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () {
                      Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                          builder: (_) => NewAppointmentPage(customerId: customer.id),
                        ),
                      );
                    },
                    child: const Text('预约下次'),
                  ),
                ),
                const SizedBox(height: 14),
                if (customer.recentVisits.isEmpty)
                  const EmptyStateCard(
                    title: '还没有到店记录',
                    message: '预约完成到店后，系统会自动生成到店记录。',
                  )
                else
                  ...customer.recentVisits.map(
                    (visit) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: VisitTile(visit: visit),
                    ),
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class NewCustomerPage extends StatefulWidget {
  const NewCustomerPage({super.key, this.customerId});

  final String? customerId;

  @override
  State<NewCustomerPage> createState() => _NewCustomerPageState();
}

class _NewCustomerPageState extends State<NewCustomerPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _wechatController;
  late final TextEditingController _tagsController;
  late final TextEditingController _notesController;
  late final TextEditingController _packageController;
  late final TextEditingController _remainingController;
  late final TextEditingController _balanceController;
  var _didLoadInitialCustomer = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _phoneController = TextEditingController();
    _wechatController = TextEditingController();
    _tagsController = TextEditingController();
    _notesController = TextEditingController();
    _packageController = TextEditingController();
    _remainingController = TextEditingController();
    _balanceController = TextEditingController(text: '¥0');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _wechatController.dispose();
    _tagsController.dispose();
    _notesController.dispose();
    _packageController.dispose();
    _remainingController.dispose();
    _balanceController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoadInitialCustomer || widget.customerId == null) {
      return;
    }
    final customer = AppStateScope.of(context).customerById(widget.customerId!);
    _nameController.text = customer.name;
    _phoneController.text = customer.phone;
    _wechatController.text =
        customer.wechatNote == '微信备注：未填写' ? '' : customer.wechatNote;
    _tagsController.text = customer.tags.join('，');
    _notesController.text =
        customer.notes == '暂无特殊偏好与注意事项。' ? '' : customer.notes;
    _packageController.text =
        customer.packageName == '未设置次卡/储值' ? '' : customer.packageName;
    _remainingController.text =
        customer.remainingCount == '未记录' ? '' : customer.remainingCount;
    _balanceController.text = customer.balance == '¥0' ? '' : customer.balance;
    _didLoadInitialCustomer = true;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final isEditing = widget.customerId != null;
    final canSave = _nameController.text.trim().isNotEmpty;

    return AppBackground(
      child: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: Text(isEditing ? '编辑客户' : '新建客户'),
            previousPageTitle: '客户',
            border: null,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                InputCard(
                  title: '基础信息',
                  children: [
                    LabeledField(
                      label: '姓名',
                      controller: _nameController,
                      placeholder: '例如：林可可',
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    LabeledField(
                      label: '手机号',
                      controller: _phoneController,
                      placeholder: '选填',
                    ),
                    const SizedBox(height: 12),
                    LabeledField(
                      label: '微信备注',
                      controller: _wechatController,
                      placeholder: '例如：微信备注：奶茶色偏好',
                    ),
                    const SizedBox(height: 12),
                    LabeledField(
                      label: '标签',
                      controller: _tagsController,
                      placeholder: '用中文逗号分隔，例如：新客户，周末约',
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                InputCard(
                  title: '卡项与余额',
                  children: [
                    LabeledField(
                      label: '次卡/储值名',
                      controller: _packageController,
                      placeholder: '例如：单色美甲次卡',
                    ),
                    const SizedBox(height: 12),
                    LabeledField(
                      label: '剩余次数',
                      controller: _remainingController,
                      placeholder: '例如：余 5 次',
                    ),
                    const SizedBox(height: 12),
                    LabeledField(
                      label: '储值余额',
                      controller: _balanceController,
                      placeholder: '例如：¥1280',
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                InputCard(
                  title: '偏好与备注',
                  children: [
                    LabeledField(
                      label: '备注',
                      controller: _notesController,
                      placeholder: '例如：偏爱低饱和色系，卸甲时手指偏敏感',
                      maxLines: 4,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                InfoBanner(
                  title: '保存后可直接预约',
                  message: '客户档案创建完成后，会立刻出现在客户列表，也能在预约页中直接选择。',
                  icon: CupertinoIcons.person_crop_circle_badge_plus,
                  tint: AppPalette.jade,
                  background: AppPalette.roseMist,
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton.filled(
                    borderRadius: BorderRadius.circular(18),
                    onPressed: !canSave
                        ? null
                        : () {
                            final tags = _tagsController.text
                                .split(RegExp(r'[，,]'))
                                .map((item) => item.trim())
                                .where((item) => item.isNotEmpty)
                                .toList();
                            final customerId = widget.customerId;
                            if (customerId == null) {
                              final newId = state.addCustomer(
                                name: _nameController.text.trim(),
                                phone: _phoneController.text.trim(),
                                wechatNote: _wechatController.text.trim(),
                                notes: _notesController.text.trim(),
                                tags: tags,
                                packageName: _packageController.text.trim(),
                                remainingCount: _remainingController.text.trim(),
                                balance: _balanceController.text.trim(),
                              );
                              Navigator.of(context).pop(newId);
                              return;
                            }
                            state.updateCustomer(
                              customerId: customerId,
                              name: _nameController.text.trim(),
                              phone: _phoneController.text.trim(),
                              wechatNote: _wechatController.text.trim(),
                              notes: _notesController.text.trim(),
                              tags: tags,
                              packageName: _packageController.text.trim(),
                              remainingCount: _remainingController.text.trim(),
                              balance: _balanceController.text.trim(),
                            );
                            Navigator.of(context).pop(customerId);
                          },
                    child: const Text(
                      '保存客户',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class NewAppointmentPage extends StatefulWidget {
  const NewAppointmentPage({
    super.key,
    this.customerId,
    this.serviceId,
    this.presetStartAt,
    this.fromFollowUpTaskId,
  });

  final String? customerId;
  final String? serviceId;
  final DateTime? presetStartAt;
  final String? fromFollowUpTaskId;

  @override
  State<NewAppointmentPage> createState() => _NewAppointmentPageState();
}

class _NewAppointmentPageState extends State<NewAppointmentPage> {
  late final TextEditingController _noteController;
  String? _customerId;
  String? _serviceId;
  late String _staffName;
  DateTime? _selectedStartAt;

  @override
  void initState() {
    super.initState();
    _staffName = '店主本人';
    _selectedStartAt = widget.presetStartAt;
    _noteController = TextEditingController(
      text: widget.fromFollowUpTaskId == null ? '' : '由回访任务直接转为预约',
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    _customerId ??= widget.customerId ?? (state.customers.isEmpty ? null : state.customers.first.id);
    _serviceId ??= widget.serviceId ?? state.services.first.id;
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);

    if (state.customers.isEmpty) {
      return AppBackground(
        child: CustomScrollView(
          slivers: [
            const CupertinoSliverNavigationBar(
              largeTitle: Text('新建预约'),
              previousPageTitle: '预约',
              border: null,
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: EmptyStateCard(
                  title: '先创建客户档案',
                  message: '当前没有客户，无法发起预约。先录入第一位客户，再回到这里继续排班。',
                  actionLabel: '去新建客户',
                  onAction: () async {
                    final customerId = await Navigator.of(context).push<String>(
                      CupertinoPageRoute<String>(
                        builder: (_) => const NewCustomerPage(),
                      ),
                    );
                    if (!context.mounted || customerId == null) {
                      return;
                    }
                    setState(() => _customerId = customerId);
                  },
                ),
              ),
            ),
          ],
        ),
      );
    }

    final customer = state.customerById(_customerId!);
    final service = state.serviceById(_serviceId!);
    final slots = state.suggestedSlotsFor(service);
    _selectedStartAt ??= widget.presetStartAt ?? slots.first;
    final selectedStartAt = _selectedStartAt!;
    final hasConflict = state.hasConflict(
      startAt: selectedStartAt,
      durationMinutes: service.durationMinutes,
    );

    return AppBackground(
      child: CustomScrollView(
        slivers: [
          const CupertinoSliverNavigationBar(
            largeTitle: Text('新建预约'),
            previousPageTitle: '预约',
            border: null,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    children: [
                      SelectionRow(
                        label: '客户',
                        value: customer.name,
                        key: const ValueKey('select-customer'),
                        onTap: () async {
                          final picked = await showChoiceSheet<String>(
                            context: context,
                            title: '选择客户',
                            options: state.customers
                                .map(
                                  (item) => ChoiceOption(
                                    value: item.id,
                                    label: item.name,
                                  ),
                                )
                                .toList(),
                          );
                          if (picked != null) {
                            setState(() => _customerId = picked);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      SelectionRow(
                        label: '项目',
                        value: service.name,
                        key: const ValueKey('select-service'),
                        onTap: () async {
                          final picked = await showChoiceSheet<String>(
                            context: context,
                            title: '选择项目',
                            options: state.services
                                .map(
                                  (item) => ChoiceOption(
                                    value: item.id,
                                    label: item.name,
                                  ),
                                )
                                .toList(),
                          );
                          if (picked != null) {
                            setState(() {
                              _serviceId = picked;
                              _selectedStartAt = null;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      SelectionRow(
                        label: '技师',
                        value: _staffName,
                        onTap: () async {
                          final picked = await showChoiceSheet<String>(
                            context: context,
                            title: '选择技师',
                            options: const [
                              ChoiceOption(value: '店主本人', label: '店主本人'),
                              ChoiceOption(value: '小鹿', label: '小鹿'),
                              ChoiceOption(value: '阿青', label: '阿青'),
                            ],
                          );
                          if (picked != null) {
                            setState(() => _staffName = picked);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      DetailRow(
                        label: '预约时长',
                        value: '${service.durationMinutes} 分钟',
                      ),
                      const SizedBox(height: 12),
                      DetailRow(label: '价格参考', value: service.priceLabel),
                      const SizedBox(height: 12),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '可选时段',
                          style: TextStyle(
                            fontSize: 15,
                            color: AppPalette.softInk,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: slots
                            .map(
                              (slot) => SelectablePill(
                                label: formatSlotLabel(slot, reference: state.businessDate),
                                selected: _isSameMinute(slot, selectedStartAt),
                                onTap: () => setState(() => _selectedStartAt = slot),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '备注',
                        style: TextStyle(
                          fontSize: 15,
                          color: AppPalette.softInk,
                        ),
                      ),
                      const SizedBox(height: 10),
                      CupertinoTextField(
                        key: const ValueKey('appointment-note'),
                        controller: _noteController,
                        maxLines: 3,
                        padding: const EdgeInsets.all(14),
                        placeholder: '例如：偏爱奶茶色，做完提醒预约下次',
                        decoration: BoxDecoration(
                          color: AppPalette.roseMist,
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                InfoBanner(
                  title: hasConflict ? '时段冲突' : '确认后生效',
                  message: hasConflict
                      ? '当前时段与已有预约重叠，建议先改用其他空档。'
                      : '保存后会加入日历、更新客户下次预约时间，并影响首页看板统计。',
                  icon: hasConflict
                      ? CupertinoIcons.exclamationmark_triangle_fill
                      : CupertinoIcons.check_mark_circled_solid,
                  tint: hasConflict ? AppPalette.coral : AppPalette.jade,
                  background: hasConflict ? AppPalette.alertMist : AppPalette.roseMist,
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton.filled(
                    key: const ValueKey('save-appointment'),
                    borderRadius: BorderRadius.circular(18),
                    onPressed: hasConflict
                        ? null
                        : () {
                            state.addAppointment(
                              customerId: _customerId!,
                              serviceId: _serviceId!,
                              startAt: selectedStartAt,
                              staffName: _staffName,
                              note: _noteController.text.trim(),
                              fromFollowUpTaskId: widget.fromFollowUpTaskId,
                            );
                            Navigator.of(context).pop();
                          },
                    child: Text(
                      widget.fromFollowUpTaskId == null ? '确认预约' : '转为预约',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class AppointmentDetailPage extends StatelessWidget {
  const AppointmentDetailPage({super.key, required this.appointmentId});

  final String appointmentId;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final appointment = state.appointmentById(appointmentId);
    final customer = state.customerById(appointment.customerId);
    final service = state.serviceById(appointment.serviceId);

    return AppBackground(
      child: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: Text(appointment.customerName),
            previousPageTitle: '预约',
            border: null,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    children: [
                      DetailRow(label: '客户', value: appointment.customerName),
                      const SizedBox(height: 12),
                      DetailRow(label: '项目', value: appointment.serviceName),
                      const SizedBox(height: 12),
                      DetailRow(
                        label: '预约时间',
                        value: formatVisitLabel(
                          appointment.startAt,
                          reference: state.businessDate,
                        ),
                      ),
                      const SizedBox(height: 12),
                      DetailRow(label: '时长', value: '${appointment.durationMinutes} 分钟'),
                      const SizedBox(height: 12),
                      DetailRow(label: '技师', value: appointment.staffName),
                      const SizedBox(height: 12),
                      DetailRow(label: '价格参考', value: service.priceLabel),
                      const SizedBox(height: 12),
                      DetailRow(label: '状态', value: appointment.status),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '服务备注',
                        style: TextStyle(fontSize: 15, color: AppPalette.softInk),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        appointment.note.isEmpty ? '暂无备注' : appointment.note,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: AppPalette.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                InfoBanner(
                  title: appointment.status == '已到店'
                      ? '闭环已完成'
                      : appointment.status == '已取消'
                          ? '当前已取消'
                          : '到店后会自动生成回访任务',
                  message: appointment.status == '已到店'
                      ? '客户档案已补上本次到店记录，并按项目周期准备下一次回访提醒。'
                      : appointment.status == '已取消'
                          ? '如果客户改约，可以重新发起新的预约。'
                          : '记录到店后，客户最近记录、首页看板和回访列表都会同步更新。',
                  icon: appointment.status == '已到店'
                      ? CupertinoIcons.check_mark_circled_solid
                      : appointment.status == '已取消'
                          ? CupertinoIcons.clear_circled_solid
                          : CupertinoIcons.arrow_turn_down_right,
                  tint: appointment.status == '待到店'
                      ? AppPalette.coral
                      : appointment.status == '已到店'
                          ? AppPalette.jade
                          : AppPalette.softInk,
                  background: appointment.status == '待到店'
                      ? AppPalette.alertMist
                      : AppPalette.roseMist,
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        color: AppPalette.roseMist,
                        borderRadius: BorderRadius.circular(18),
                        onPressed: () {
                          Navigator.of(context).push(
                            CupertinoPageRoute<void>(
                              builder: (_) =>
                                  CustomerDetailPage(customerId: customer.id),
                            ),
                          );
                        },
                        child: const Text(
                          '看客户档案',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppPalette.ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        color: appointment.status == '待到店'
                            ? AppPalette.ink
                            : AppPalette.line,
                        borderRadius: BorderRadius.circular(18),
                        onPressed: appointment.status == '待到店'
                            ? () {
                                Navigator.of(context).push(
                                  CupertinoPageRoute<void>(
                                    builder: (_) => RecordVisitPage(
                                      appointmentId: appointment.id,
                                    ),
                                  ),
                                );
                              }
                            : null,
                        child: const Text(
                          '记录到店',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: CupertinoColors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    color: appointment.status == '待到店'
                        ? AppPalette.alertMist
                        : AppPalette.line,
                    borderRadius: BorderRadius.circular(18),
                    onPressed: appointment.status == '待到店'
                        ? () async {
                            final confirmed = await showConfirmDialog(
                              context,
                              title: '取消预约',
                              message: '会把这条预约改成已取消，并释放当前时段。',
                              confirmLabel: '取消预约',
                              destructive: true,
                            );
                            if (!confirmed || !context.mounted) {
                              return;
                            }
                            state.cancelAppointment(appointment.id);
                            Navigator.of(context).pop();
                          }
                        : null,
                    child: const Text(
                      '标记取消',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.ink,
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class RecordVisitPage extends StatefulWidget {
  const RecordVisitPage({super.key, required this.appointmentId});

  final String appointmentId;

  @override
  State<RecordVisitPage> createState() => _RecordVisitPageState();
}

class _RecordVisitPageState extends State<RecordVisitPage> {
  late final TextEditingController _amountController;
  late final TextEditingController _packageController;
  late final TextEditingController _storedValueController;
  late final TextEditingController _noteController;
  var _didLoadInitialValues = false;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController();
    _packageController = TextEditingController(text: '0');
    _storedValueController = TextEditingController(text: '0');
    _noteController = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoadInitialValues) {
      return;
    }
    final state = AppStateScope.of(context);
    final appointment = state.appointmentById(widget.appointmentId);
    final customer = state.customerById(appointment.customerId);
    final service = state.serviceById(appointment.serviceId);
    _amountController.text = service.priceLabel;
    final remainingCount = _parseLeadingInt(customer.remainingCount);
    _packageController.text = remainingCount != null && remainingCount > 0 ? '1' : '0';
    _noteController.text = appointment.note;
    _didLoadInitialValues = true;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _packageController.dispose();
    _storedValueController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final appointment = state.appointmentById(widget.appointmentId);
    final customer = state.customerById(appointment.customerId);
    final service = state.serviceById(appointment.serviceId);

    return AppBackground(
      child: CustomScrollView(
        slivers: [
          const CupertinoSliverNavigationBar(
            largeTitle: Text('记录到店'),
            previousPageTitle: '预约',
            border: null,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    children: [
                      DetailRow(label: '客户', value: customer.name),
                      const SizedBox(height: 12),
                      DetailRow(label: '项目', value: service.name),
                      const SizedBox(height: 12),
                      DetailRow(
                        label: '到店时间',
                        value: formatVisitLabel(
                          appointment.startAt,
                          reference: state.businessDate,
                        ),
                      ),
                      const SizedBox(height: 12),
                      DetailRow(label: '当前卡次', value: customer.remainingCount),
                      const SizedBox(height: 12),
                      DetailRow(label: '当前储值', value: customer.balance),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                InputCard(
                  title: '本次结算',
                  children: [
                    LabeledField(
                      label: '实收金额',
                      controller: _amountController,
                      placeholder: '例如：¥268',
                    ),
                    const SizedBox(height: 12),
                    LabeledField(
                      label: '扣次',
                      controller: _packageController,
                      placeholder: '例如：1',
                    ),
                    const SizedBox(height: 12),
                    LabeledField(
                      label: '扣储值',
                      controller: _storedValueController,
                      placeholder: '例如：100',
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                InputCard(
                  title: '补充记录',
                  children: [
                    LabeledField(
                      label: '备注',
                      controller: _noteController,
                      placeholder: '例如：补了两根睫毛，提醒两周后回访',
                      maxLines: 4,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const InfoBanner(
                  title: '保存后会自动联动',
                  message: '客户最近记录、卡次余额、回访任务和首页统计会一起更新。',
                  icon: CupertinoIcons.check_mark_circled_solid,
                  tint: AppPalette.jade,
                  background: AppPalette.roseMist,
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton.filled(
                    borderRadius: BorderRadius.circular(18),
                    onPressed: () {
                      state.markAppointmentArrived(
                        appointment.id,
                        amount: _amountController.text.trim(),
                        packageDeductCount:
                            _parseLeadingInt(_packageController.text.trim()) ?? 0,
                        storedValueDeduct:
                            _parseCurrencyValue(_storedValueController.text.trim()) ?? 0,
                        note: _noteController.text.trim(),
                      );
                      Navigator.of(context)
                        ..pop()
                        ..pop();
                    },
                    child: const Text(
                      '确认到店',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class FollowUpRecordPage extends StatefulWidget {
  const FollowUpRecordPage({super.key, required this.taskId});

  final String taskId;

  @override
  State<FollowUpRecordPage> createState() => _FollowUpRecordPageState();
}

class _FollowUpRecordPageState extends State<FollowUpRecordPage> {
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final task = state.taskById(widget.taskId);
    final customer = state.customerById(task.customerId);

    return AppBackground(
      child: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: Text(customer.name),
            previousPageTitle: '回访',
            border: null,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    children: [
                      DetailRow(label: '项目', value: task.serviceName),
                      const SizedBox(height: 12),
                      DetailRow(
                        label: '建议回访日',
                        value: formatDueLabel(task.dueAt, reference: state.businessDate),
                      ),
                      const SizedBox(height: 12),
                      DetailRow(label: '状态', value: task.status),
                      const SizedBox(height: 12),
                      DetailRow(label: '原因', value: task.reason),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const SectionHeader(title: '推荐话术'),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppPalette.ink,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Text(
                    task.script,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.6,
                      color: CupertinoColors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppPalette.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '联系记录',
                        style: TextStyle(fontSize: 15, color: AppPalette.softInk),
                      ),
                      const SizedBox(height: 10),
                      CupertinoTextField(
                        key: const ValueKey('followup-note'),
                        controller: _noteController,
                        maxLines: 3,
                        padding: const EdgeInsets.all(14),
                        placeholder: task.lastNote.isEmpty ? '记录客户回复' : task.lastNote,
                        decoration: BoxDecoration(
                          color: AppPalette.roseMist,
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (task.status == '已预约')
                  InfoBanner(
                    title: '已完成闭环',
                    message:
                        '客户已预约 ${formatVisitLabel(customer.nextVisitAt, reference: state.businessDate)}，任务已从待回访转为待到店。',
                    icon: CupertinoIcons.check_mark_circled_solid,
                    tint: AppPalette.jade,
                    background: AppPalette.roseMist,
                  )
                else
                  const InfoBanner(
                    title: '下一步',
                    message: '可以先记联系结果，也可以直接转成预约，让回访闭环落到日历。',
                    icon: CupertinoIcons.arrow_turn_down_right,
                    tint: AppPalette.coral,
                    background: AppPalette.alertMist,
                  ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        color: AppPalette.roseMist,
                        borderRadius: BorderRadius.circular(18),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: task.script));
                          if (!context.mounted) {
                            return;
                          }
                          await showInfoDialog(
                            context,
                            title: '已复制',
                            message: '回访话术已复制到剪贴板。',
                          );
                        },
                        child: const Text(
                          '复制话术',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppPalette.ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: CupertinoButton(
                        key: const ValueKey('mark-contacted'),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        color: AppPalette.ink,
                        borderRadius: BorderRadius.circular(18),
                        onPressed: () {
                          state.updateFollowUpStatus(
                            task.id,
                            '已联系',
                            note: _noteController.text.trim(),
                          );
                        },
                        child: const Text(
                          '记为已联系',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: CupertinoColors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    color: AppPalette.alertMist,
                    borderRadius: BorderRadius.circular(18),
                    onPressed: task.status == '已预约'
                        ? null
                        : () {
                            state.updateFollowUpStatus(
                              task.id,
                              '待跟进',
                              note: _noteController.text.trim(),
                            );
                          },
                    child: const Text(
                      '记为待跟进',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton.filled(
                    key: const ValueKey('convert-followup-to-appointment'),
                    borderRadius: BorderRadius.circular(18),
                    onPressed: task.status == '已预约'
                        ? null
                        : () {
                            Navigator.of(context).push(
                              CupertinoPageRoute<void>(
                                builder: (_) => NewAppointmentPage(
                                  customerId: task.customerId,
                                  serviceId: task.serviceId,
                                  fromFollowUpTaskId: task.id,
                                ),
                              ),
                            );
                          },
                    child: const Text(
                      '转成预约',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppPalette.roseMist, AppPalette.ivory],
        ),
      ),
      child: Stack(
        children: [
          const Positioned(
            top: -60,
            right: -30,
            child: AmbientOrb(
              size: 180,
              colors: [AppPalette.blush, AppPalette.peach],
            ),
          ),
          const Positioned(
            left: -40,
            top: 260,
            child: AmbientOrb(
              size: 140,
              colors: [AppPalette.roseMist, AppPalette.blush],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class DashboardHero extends StatelessWidget {
  const DashboardHero({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppPalette.coral, AppPalette.peach],
        ),
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: AppPalette.coral.withValues(alpha: 0.18),
            blurRadius: 28,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '今天 ${state.todayAppointments.length} 单预约',
                      style: const TextStyle(
                        fontSize: 31,
                        fontWeight: FontWeight.w700,
                        color: CupertinoColors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '今日到店 ${state.todayArrivedCount} 人，待回访 ${state.pendingFollowUpCount + state.followUpNeedTrackCount} 人，有 ${state.expiringCustomers.length} 张次卡或储值将在 7 天内到期。',
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.45,
                        color: AppPalette.warmWhite,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Icon(
                CupertinoIcons.sparkles,
                color: CupertinoColors.white,
                size: 30,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: StatBadge(label: '空档', value: '${state.openSlots.length} 段'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatBadge(label: '待联系', value: '${state.pendingFollowUpCount}'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatBadge(label: '已预约', value: '${state.followUpBookedCount}'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  color: CupertinoColors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(18),
                  onPressed: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => const NewAppointmentPage(),
                      ),
                    );
                  },
                  child: const Text(
                    '快速新增预约',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: CupertinoColors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  color: AppPalette.ink.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(18),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: state.topFollowUpScript),
                    );
                    if (!context.mounted) {
                      return;
                    }
                    await showInfoDialog(
                      context,
                      title: '已复制',
                      message: '首页已复制一条优先回访话术。',
                    );
                  },
                  child: const Text(
                    '复制回访话术',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: CupertinoColors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ScheduleBoard extends StatelessWidget {
  const ScheduleBoard({
    super.key,
    required this.markers,
    required this.appointments,
    required this.onTap,
  });

  final List<DayMarker> markers;
  final List<AppointmentEntry> appointments;
  final ValueChanged<AppointmentEntry> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: CupertinoColors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(
        children: [
          Row(
            children: markers
                .map(
                  (day) => Expanded(
                    child: Column(
                      children: [
                        Text(
                          day.weekday,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppPalette.softInk,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: day.selected ? AppPalette.coral : AppPalette.roseMist,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            day.day,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: day.selected
                                  ? CupertinoColors.white
                                  : AppPalette.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 20),
          if (appointments.isEmpty)
            const EmptyStateCard(
              title: '当天没有预约',
              message: '点击右上角加号，或者从首页空档直接建预约。',
            )
          else
            ...appointments.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AppointmentRow(item: item, onTap: () => onTap(item)),
              ),
            ),
        ],
      ),
    );
  }
}

class ConflictBanner extends StatelessWidget {
  const ConflictBanner({super.key, required this.conflict});

  final ConflictEntry conflict;

  @override
  Widget build(BuildContext context) {
    return InfoBanner(
      title: '冲突提醒',
      message:
          '${formatTime(conflict.current.startAt)} 的 ${conflict.current.serviceName} 和 ${formatTime(conflict.next.startAt)} 的 ${conflict.next.serviceName} 时间重叠，建议把后一个预约顺延。',
      icon: CupertinoIcons.exclamationmark_triangle_fill,
      tint: AppPalette.coral,
      background: AppPalette.alertMist,
    );
  }
}

class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.title,
    required this.message,
    required this.icon,
    required this.tint,
    required this.background,
  });

  final String title;
  final String message;
  final IconData icon;
  final Color tint;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: tint, size: 18),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppPalette.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: const TextStyle(
              fontSize: 15,
              height: 1.45,
              color: AppPalette.softInk,
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyStateCard extends StatelessWidget {
  const EmptyStateCard({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: CupertinoColors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppPalette.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: const TextStyle(
              fontSize: 15,
              height: 1.5,
              color: AppPalette.softInk,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

class InputCard extends StatelessWidget {
  const InputCard({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: CupertinoColors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppPalette.ink,
            ),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.controller,
    required this.placeholder,
    this.maxLines = 1,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String placeholder;
  final int maxLines;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 15, color: AppPalette.softInk),
        ),
        const SizedBox(height: 10),
        CupertinoTextField(
          controller: controller,
          maxLines: maxLines,
          onChanged: onChanged,
          padding: const EdgeInsets.all(14),
          placeholder: placeholder,
          decoration: BoxDecoration(
            color: AppPalette.roseMist,
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ],
    );
  }
}

class FeaturePoster extends StatelessWidget {
  const FeaturePoster({super.key, required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: CupertinoColors.white.withValues(alpha: 0.58),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppPalette.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.ink,
                ),
              ),
              const SizedBox(height: 14),
              ...items.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        margin: const EdgeInsets.only(top: 2),
                        decoration: BoxDecoration(
                          color: AppPalette.coral.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          CupertinoIcons.check_mark,
                          size: 12,
                          color: AppPalette.coral,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          item,
                          style: const TextStyle(
                            fontSize: 15,
                            height: 1.5,
                            color: AppPalette.softInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: AppPalette.ink,
            ),
          ),
        ),
        if (trailing case final Widget action) action,
      ],
    );
  }
}

class AppointmentTile extends StatelessWidget {
  const AppointmentTile({super.key, required this.item, required this.onTap});

  final AppointmentEntry item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: CupertinoColors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppPalette.line),
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: item.highlightColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.center,
              child: Text(
                formatTime(item.startAt),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: item.highlightColor,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.customerName,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${item.serviceName} · ${item.durationMinutes} 分钟',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppPalette.softInk,
                    ),
                  ),
                  const SizedBox(height: 8),
                  StatusLozenge(
                    label: item.status,
                    backgroundColor: item.highlightColor.withValues(alpha: 0.12),
                    foregroundColor: item.highlightColor,
                  ),
                ],
              ),
            ),
            const Icon(
              CupertinoIcons.chevron_forward,
              color: AppPalette.softInk,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

class AppointmentRow extends StatelessWidget {
  const AppointmentRow({super.key, required this.item, required this.onTap});

  final AppointmentEntry item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 58,
            child: Text(
              formatTime(item.startAt),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppPalette.softInk,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: item.highlightColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.customerName,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${item.serviceName} · ${item.durationMinutes} 分钟 · ${item.status}',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppPalette.softInk,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ExpiringCardTile extends StatelessWidget {
  const ExpiringCardTile({super.key, required this.customer});

  final Customer customer;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: CupertinoColors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppPalette.line),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppPalette.alertMist,
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: const Icon(
              CupertinoIcons.creditcard_fill,
              color: AppPalette.coral,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  customer.name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${customer.packageName} · ${customer.remainingCount}',
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppPalette.softInk,
                  ),
                ),
              ],
            ),
          ),
          Text(
            describeExpire(customer.expireAt, state.businessDate),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppPalette.coral,
            ),
          ),
        ],
      ),
    );
  }
}

class CustomerTile extends StatelessWidget {
  const CustomerTile({
    super.key,
    required this.customer,
    required this.highlight,
    required this.onTap,
  });

  final Customer customer;
  final bool highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: CupertinoColors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: highlight ? AppPalette.coral : AppPalette.line),
        ),
        child: Row(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppPalette.peach, AppPalette.coral],
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.center,
              child: Text(
                customer.name.characters.first,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: CupertinoColors.white,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customer.name,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${customer.packageName} · ${customer.remainingCount}',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppPalette.softInk,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '下次预约 ${formatVisitLabel(customer.nextVisitAt)}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppPalette.softInk,
                    ),
                  ),
                ],
              ),
            ),
            if (highlight)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Icon(
                  CupertinoIcons.sparkles,
                  color: AppPalette.coral,
                  size: 16,
                ),
              ),
            const Icon(
              CupertinoIcons.chevron_forward,
              color: AppPalette.softInk,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

class FollowUpTile extends StatelessWidget {
  const FollowUpTile({super.key, required this.task, required this.onTap});

  final FollowUpTask task;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: CupertinoColors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppPalette.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    task.customerName,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.ink,
                    ),
                  ),
                ),
                StatusLozenge(
                  label: task.status,
                  backgroundColor: task.tint.withValues(alpha: 0.12),
                  foregroundColor: task.tint,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${task.serviceName} · ${formatDueLabel(task.dueAt)}',
              style: const TextStyle(fontSize: 14, color: AppPalette.softInk),
            ),
            const SizedBox(height: 10),
            Text(
              task.reason,
              style: const TextStyle(
                fontSize: 15,
                height: 1.45,
                color: AppPalette.softInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VisitTile extends StatelessWidget {
  const VisitTile({super.key, required this.visit});

  final VisitRecord visit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: CupertinoColors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  visit.dateLabel,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.ink,
                  ),
                ),
              ),
              Text(
                visit.amount,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.coral,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            visit.summary,
            style: const TextStyle(
              fontSize: 14,
              height: 1.45,
              color: AppPalette.softInk,
            ),
          ),
        ],
      ),
    );
  }
}

class DetailRow extends StatelessWidget {
  const DetailRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 15, color: AppPalette.softInk),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppPalette.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class SelectionRow extends StatelessWidget {
  const SelectionRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 15, color: AppPalette.softInk),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppPalette.ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            CupertinoIcons.chevron_down,
            size: 16,
            color: AppPalette.softInk,
          ),
        ],
      ),
    );
  }
}

class StatusLozenge extends StatelessWidget {
  const StatusLozenge({
    super.key,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: foregroundColor,
        ),
      ),
    );
  }
}

class StatBadge extends StatelessWidget {
  const StatBadge({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: CupertinoColors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: CupertinoColors.white),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: CupertinoColors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsStatCard extends StatelessWidget {
  const SettingsStatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.tint,
    required this.background,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color tint;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: CupertinoColors.white.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: tint),
          ),
          const SizedBox(height: 18),
          Text(
            value,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: AppPalette.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              color: AppPalette.softInk,
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsInfoCard extends StatelessWidget {
  const SettingsInfoCard({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppPalette.ivory,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: CupertinoColors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 22, color: AppPalette.ink),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  message,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.5,
                    color: AppPalette.softInk,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsActionTile extends StatelessWidget {
  const SettingsActionTile({
    super.key,
    required this.icon,
    required this.iconTint,
    required this.iconBackground,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.onTap,
  });

  final IconData icon;
  final Color iconTint;
  final Color iconBackground;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppPalette.ivory,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: iconBackground,
                borderRadius: BorderRadius.circular(16),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 22, color: iconTint),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      color: AppPalette.softInk,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            trailing,
          ],
        ),
      ),
    );
  }
}

class SegmentCapsule extends StatelessWidget {
  const SegmentCapsule({
    super.key,
    required this.label,
    required this.selected,
  });

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: selected ? AppPalette.coral : AppPalette.roseMist,
        borderRadius: BorderRadius.circular(14),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: selected ? CupertinoColors.white : AppPalette.ink,
        ),
      ),
    );
  }
}

class OpenSlotPill extends StatelessWidget {
  const OpenSlotPill({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: CupertinoColors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppPalette.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: onTap == null ? AppPalette.softInk : AppPalette.ink,
          ),
        ),
      ),
    );
  }
}

class SelectablePill extends StatelessWidget {
  const SelectablePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppPalette.coral : AppPalette.roseMist,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: selected ? CupertinoColors.white : AppPalette.ink,
          ),
        ),
      ),
    );
  }
}

class AmbientOrb extends StatelessWidget {
  const AmbientOrb({super.key, required this.size, required this.colors});

  final double size;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(colors: colors),
        ),
      ),
    );
  }
}

class AppPalette {
  static const coral = Color(0xFFF36C63);
  static const peach = Color(0xFFFFB08A);
  static const ivory = Color(0xFFFFF8F3);
  static const ink = Color(0xFF5A403A);
  static const softInk = Color(0xFF866A63);
  static const line = Color(0xFFF0D7CB);
  static const blush = Color(0xFFFFE8DF);
  static const roseMist = Color(0xFFFFF2EB);
  static const alertMist = Color(0xFFFFEFE7);
  static const warmWhite = Color(0xFFFFF6F2);
  static const transparent = Color(0x00000000);
  static const jade = Color(0xFF6E9B77);
  static const gold = Color(0xFFC08B3C);
}

class ServiceTemplate {
  const ServiceTemplate({
    required this.id,
    required this.name,
    required this.priceLabel,
    required this.durationMinutes,
    required this.revisitDays,
    required this.highlightColor,
  });

  final String id;
  final String name;
  final String priceLabel;
  final int durationMinutes;
  final int revisitDays;
  final Color highlightColor;
}

class AppointmentEntry {
  AppointmentEntry({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.serviceId,
    required this.serviceName,
    required this.colorValue,
    required this.staffName,
    required this.startAt,
    required this.durationMinutes,
    required this.status,
    required this.note,
  });

  final String id;
  final String customerId;
  String customerName;
  final String serviceId;
  String serviceName;
  int colorValue;
  final String staffName;
  final DateTime startAt;
  final int durationMinutes;
  String status;
  final String note;

  DateTime get endAt => startAt.add(Duration(minutes: durationMinutes));
  Color get highlightColor => Color(colorValue);

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'customerId': customerId,
      'customerName': customerName,
      'serviceId': serviceId,
      'serviceName': serviceName,
      'colorValue': colorValue,
      'staffName': staffName,
      'startAt': startAt.toIso8601String(),
      'durationMinutes': durationMinutes,
      'status': status,
      'note': note,
    };
  }

  factory AppointmentEntry.fromJson(Map<String, dynamic> json) {
    return AppointmentEntry(
      id: json['id'] as String,
      customerId: json['customerId'] as String,
      customerName: json['customerName'] as String,
      serviceId: json['serviceId'] as String,
      serviceName: json['serviceName'] as String,
      colorValue: json['colorValue'] as int,
      staffName: json['staffName'] as String,
      startAt: DateTime.parse(json['startAt'] as String),
      durationMinutes: json['durationMinutes'] as int,
      status: json['status'] as String,
      note: json['note'] as String,
    );
  }
}

class Customer {
  Customer({
    required this.id,
    required this.name,
    required this.phone,
    required this.wechatNote,
    required this.packageStatus,
    required this.packageName,
    required this.remainingCount,
    required this.balance,
    required this.expireAt,
    required this.lastVisitAt,
    required this.nextVisitAt,
    required this.notes,
    required this.tags,
    required this.recentVisits,
    required this.lastAction,
  });

  final String id;
  String name;
  String phone;
  String wechatNote;
  String packageStatus;
  String packageName;
  String remainingCount;
  String balance;
  DateTime expireAt;
  DateTime lastVisitAt;
  DateTime? nextVisitAt;
  String notes;
  final List<String> tags;
  final List<VisitRecord> recentVisits;
  String lastAction;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'wechatNote': wechatNote,
      'packageStatus': packageStatus,
      'packageName': packageName,
      'remainingCount': remainingCount,
      'balance': balance,
      'expireAt': expireAt.toIso8601String(),
      'lastVisitAt': lastVisitAt.toIso8601String(),
      'nextVisitAt': nextVisitAt?.toIso8601String(),
      'notes': notes,
      'tags': tags,
      'recentVisits': recentVisits.map((item) => item.toJson()).toList(),
      'lastAction': lastAction,
    };
  }

  factory Customer.fromJson(Map<String, dynamic> json) {
    return Customer(
      id: json['id'] as String,
      name: json['name'] as String,
      phone: json['phone'] as String,
      wechatNote: json['wechatNote'] as String,
      packageStatus: json['packageStatus'] as String,
      packageName: json['packageName'] as String,
      remainingCount: json['remainingCount'] as String,
      balance: json['balance'] as String,
      expireAt: DateTime.parse(json['expireAt'] as String),
      lastVisitAt: DateTime.parse(json['lastVisitAt'] as String),
      nextVisitAt: switch (json['nextVisitAt']) {
        final String value => DateTime.parse(value),
        _ => null,
      },
      notes: json['notes'] as String,
      tags: (json['tags'] as List<dynamic>).cast<String>(),
      recentVisits: (json['recentVisits'] as List<dynamic>)
          .map((item) => VisitRecord.fromJson(item as Map<String, dynamic>))
          .toList(),
      lastAction: json['lastAction'] as String,
    );
  }
}

class VisitRecord {
  const VisitRecord({
    required this.dateAt,
    required this.amount,
    required this.summary,
  });

  final DateTime dateAt;
  final String amount;
  final String summary;

  String get dateLabel => formatMonthDay(dateAt);

  Map<String, dynamic> toJson() {
    return {
      'dateAt': dateAt.toIso8601String(),
      'amount': amount,
      'summary': summary,
    };
  }

  factory VisitRecord.fromJson(Map<String, dynamic> json) {
    return VisitRecord(
      dateAt: DateTime.parse(json['dateAt'] as String),
      amount: json['amount'] as String,
      summary: json['summary'] as String,
    );
  }
}

class FollowUpTask {
  FollowUpTask({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.serviceId,
    required this.serviceName,
    required this.dueAt,
    required this.status,
    required this.reason,
    required this.script,
    required this.colorValue,
    required this.lastNote,
  });

  final String id;
  final String customerId;
  String customerName;
  final String serviceId;
  String serviceName;
  DateTime dueAt;
  String status;
  String reason;
  String script;
  int colorValue;
  String lastNote;

  Color get tint => Color(colorValue);

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'customerId': customerId,
      'customerName': customerName,
      'serviceId': serviceId,
      'serviceName': serviceName,
      'dueAt': dueAt.toIso8601String(),
      'status': status,
      'reason': reason,
      'script': script,
      'colorValue': colorValue,
      'lastNote': lastNote,
    };
  }

  factory FollowUpTask.fromJson(Map<String, dynamic> json) {
    return FollowUpTask(
      id: json['id'] as String,
      customerId: json['customerId'] as String,
      customerName: json['customerName'] as String,
      serviceId: json['serviceId'] as String,
      serviceName: json['serviceName'] as String,
      dueAt: DateTime.parse(json['dueAt'] as String),
      status: json['status'] as String,
      reason: json['reason'] as String,
      script: json['script'] as String,
      colorValue: json['colorValue'] as int,
      lastNote: json['lastNote'] as String,
    );
  }
}

class DayMarker {
  const DayMarker({
    required this.weekday,
    required this.day,
    required this.selected,
  });

  final String weekday;
  final String day;
  final bool selected;
}

class OpenSlot {
  const OpenSlot({required this.startAt, required this.endAt});

  final DateTime startAt;
  final DateTime endAt;

  int get durationMinutes => endAt.difference(startAt).inMinutes;
  String get label => '${formatTime(startAt)} - ${formatTime(endAt)}';
}

class ConflictEntry {
  const ConflictEntry({required this.current, required this.next});

  final AppointmentEntry current;
  final AppointmentEntry next;
}

class ChoiceOption<T> {
  const ChoiceOption({required this.value, required this.label});

  final T value;
  final String label;
}

class AppSnapshot {
  const AppSnapshot({
    required this.hasCompletedOnboarding,
    required this.notificationsEnabled,
    required this.isDemoData,
    required this.customers,
    required this.appointments,
    required this.followUps,
  });

  final bool hasCompletedOnboarding;
  final bool notificationsEnabled;
  final bool isDemoData;
  final List<Customer> customers;
  final List<AppointmentEntry> appointments;
  final List<FollowUpTask> followUps;

  Map<String, dynamic> toJson() {
    return {
      'schemaVersion': 1,
      'hasCompletedOnboarding': hasCompletedOnboarding,
      'notificationsEnabled': notificationsEnabled,
      'isDemoData': isDemoData,
      'customers': customers.map((item) => item.toJson()).toList(),
      'appointments': appointments.map((item) => item.toJson()).toList(),
      'followUps': followUps.map((item) => item.toJson()).toList(),
    };
  }

  factory AppSnapshot.fromJson(Map<String, dynamic> json) {
    return AppSnapshot(
      hasCompletedOnboarding: json['hasCompletedOnboarding'] as bool? ?? false,
      notificationsEnabled: json['notificationsEnabled'] as bool? ?? false,
      isDemoData: json['isDemoData'] as bool? ?? false,
      customers: (json['customers'] as List<dynamic>? ?? const [])
          .map((item) => Customer.fromJson(item as Map<String, dynamic>))
          .toList(),
      appointments: (json['appointments'] as List<dynamic>? ?? const [])
          .map((item) => AppointmentEntry.fromJson(item as Map<String, dynamic>))
          .toList(),
      followUps: (json['followUps'] as List<dynamic>? ?? const [])
          .map((item) => FollowUpTask.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

abstract class AppPersistence {
  Future<AppSnapshot?> read();
  Future<void> write(AppSnapshot snapshot);
  Future<void> clear();
}

class MemoryAppPersistence implements AppPersistence {
  const MemoryAppPersistence();

  @override
  Future<void> clear() async {}

  @override
  Future<AppSnapshot?> read() async => null;

  @override
  Future<void> write(AppSnapshot snapshot) async {}
}

class SharedPrefsAppPersistence implements AppPersistence {
  SharedPrefsAppPersistence._(this._prefs);

  static const _storageKey = 'liukeben_snapshot_v1';
  final SharedPreferences _prefs;

  static Future<SharedPrefsAppPersistence> create() async {
    final prefs = await SharedPreferences.getInstance();
    return SharedPrefsAppPersistence._(prefs);
  }

  @override
  Future<void> clear() async {
    await _prefs.remove(_storageKey);
  }

  @override
  Future<AppSnapshot?> read() async {
    final payload = _prefs.getString(_storageKey);
    if (payload == null || payload.isEmpty) {
      return null;
    }

    try {
      final json = jsonDecode(payload) as Map<String, dynamic>;
      return AppSnapshot.fromJson(json);
    } catch (_) {
      await clear();
      return null;
    }
  }

  @override
  Future<void> write(AppSnapshot snapshot) async {
    await _prefs.setString(_storageKey, jsonEncode(snapshot.toJson()));
  }
}

abstract class AppNotificationService {
  Future<bool> requestPermission();
  Future<void> sync({
    required bool enabled,
    required List<AppointmentEntry> appointments,
    required List<FollowUpTask> followUps,
    required List<Customer> customers,
  });
}

class NoopNotificationService implements AppNotificationService {
  const NoopNotificationService();

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> sync({
    required bool enabled,
    required List<AppointmentEntry> appointments,
    required List<FollowUpTask> followUps,
    required List<Customer> customers,
  }) async {}
}

class LocalNotificationService implements AppNotificationService {
  LocalNotificationService._(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;

  static Future<AppNotificationService> create() async {
    if (kIsWeb) {
      return const NoopNotificationService();
    }

    try {
      tz.initializeTimeZones();
      if (!Platform.isLinux && !Platform.isWindows) {
        final timezone = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(timezone.identifier));
      }

      final plugin = FlutterLocalNotificationsPlugin();
      const initializationSettings = InitializationSettings(
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );
      await plugin.initialize(settings: initializationSettings);
      return LocalNotificationService._(plugin);
    } catch (_) {
      return const NoopNotificationService();
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (Platform.isIOS || Platform.isMacOS) {
      final granted = await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      return granted ?? false;
    }

    if (Platform.isAndroid) {
      final granted = await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      return granted ?? false;
    }

    return false;
  }

  @override
  Future<void> sync({
    required bool enabled,
    required List<AppointmentEntry> appointments,
    required List<FollowUpTask> followUps,
    required List<Customer> customers,
  }) async {
    await _plugin.cancelAll();
    if (!enabled) {
      return;
    }

    final now = DateTime.now();

    for (final appointment in appointments) {
      if (appointment.status != '待到店') {
        continue;
      }
      final reminderAt = appointment.startAt.subtract(const Duration(hours: 2));
      final scheduledAt = reminderAt.isAfter(now)
          ? reminderAt
          : appointment.startAt.subtract(const Duration(minutes: 15));
      if (!scheduledAt.isAfter(now)) {
        continue;
      }
      await _schedule(
        id: _notificationId('appointment:${appointment.id}'),
        title: '预约提醒',
        body: '${appointment.customerName} ${formatVisitLabel(appointment.startAt)} 到店，项目：${appointment.serviceName}',
        scheduledAt: scheduledAt,
      );
    }

    for (final task in followUps) {
      if (task.status == '已预约') {
        continue;
      }
      final reminderAt = DateTime(task.dueAt.year, task.dueAt.month, task.dueAt.day, 10);
      if (!reminderAt.isAfter(now)) {
        continue;
      }
      await _schedule(
        id: _notificationId('followup:${task.id}'),
        title: '回访提醒',
        body: '${task.customerName} 今天需要回访，项目：${task.serviceName}',
        scheduledAt: reminderAt,
      );
    }

    for (final customer in customers) {
      final reminderAt = DateTime(
        customer.expireAt.year,
        customer.expireAt.month,
        customer.expireAt.day,
        10,
      ).subtract(const Duration(days: 1));
      if (!reminderAt.isAfter(now)) {
        continue;
      }
      await _schedule(
        id: _notificationId('expire:${customer.id}'),
        title: '卡项到期提醒',
        body: '${customer.name} 的 ${customer.packageName} 明天到期，建议尽快联系安排。',
        scheduledAt: reminderAt,
      );
    }
  }

  Future<void> _schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
  }) async {
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(scheduledAt, tz.local),
      notificationDetails: const NotificationDetails(
        iOS: DarwinNotificationDetails(
          presentBanner: true,
          presentList: true,
        ),
        android: AndroidNotificationDetails(
          'liukeben_default',
          '经营提醒',
          channelDescription: '预约、回访与卡项到期提醒',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }
}

class AppReleaseInfo {
  const AppReleaseInfo({
    required this.appName,
    required this.version,
    required this.buildNumber,
  });

  const AppReleaseInfo.fallback()
      : appName = '留客本',
        version = '1.0.0',
        buildNumber = '1';

  final String appName;
  final String version;
  final String buildNumber;

  static Future<AppReleaseInfo> load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return AppReleaseInfo(
        appName: info.appName.isEmpty ? '留客本' : info.appName,
        version: info.version,
        buildNumber: info.buildNumber,
      );
    } catch (_) {
      return const AppReleaseInfo.fallback();
    }
  }
}

Future<T?> showChoiceSheet<T>({
  required BuildContext context,
  required String title,
  required List<ChoiceOption<T>> options,
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (context) => CupertinoActionSheet(
      title: Text(title),
      actions: options
          .map(
            (option) => CupertinoActionSheetAction(
              onPressed: () => Navigator.of(context).pop(option.value),
              child: Text(option.label),
            ),
          )
          .toList(),
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('取消'),
      ),
    ),
  );
}

Future<void> showInfoDialog(
  BuildContext context, {
  required String title,
  required String message,
}) {
  return showCupertinoDialog<void>(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(message),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('知道了'),
        ),
      ],
    ),
  );
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final result = await showCupertinoDialog<bool>(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(message),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: destructive,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

String formatTime(DateTime time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String formatMonthDay(DateTime time) => '${time.month} 月 ${time.day} 日';

String formatYmd(DateTime time) =>
    '${time.year}.${time.month.toString().padLeft(2, '0')}.${time.day.toString().padLeft(2, '0')}';

String formatVisitLabel(DateTime? time, {DateTime? reference}) {
  if (time == null) {
    return '未安排';
  }

  final today = _startOfDay(reference ?? DateTime.now());
  if (_isSameDay(time, today)) {
    return '今天 ${formatTime(time)}';
  }
  if (_isSameDay(time, today.add(const Duration(days: 1)))) {
    return '明天 ${formatTime(time)}';
  }
  if (_isSameDay(time, today.subtract(const Duration(days: 1)))) {
    return '昨天 ${formatTime(time)}';
  }
  return '${time.month} 月 ${time.day} 日 ${formatTime(time)}';
}

String formatDueLabel(DateTime time, {DateTime? reference}) {
  final today = _startOfDay(reference ?? DateTime.now());
  final gap = _startOfDay(time).difference(today).inDays;
  if (gap == 0) {
    return '今天';
  }
  if (gap == 1) {
    return '明天';
  }
  if (gap == -1) {
    return '昨天';
  }
  if (gap > 1) {
    return '$gap 天后';
  }
  return '${gap.abs()} 天前';
}

String describeExpire(DateTime expireAt, DateTime today) {
  final days = _startOfDay(expireAt).difference(_startOfDay(today)).inDays;
  if (days == 0) {
    return '今天到期';
  }
  if (days > 0) {
    return '$days 天后';
  }
  return '已过期 ${days.abs()} 天';
}

String formatSlotLabel(DateTime slot, {DateTime? reference}) {
  final today = _startOfDay(reference ?? DateTime.now());
  final prefix = _isSameDay(slot, today)
      ? '今天'
      : _isSameDay(slot, today.add(const Duration(days: 1)))
          ? '明天'
          : '${slot.month}/${slot.day}';
  return '$prefix ${formatTime(slot)}';
}

bool _isSameDay(DateTime left, DateTime right) {
  return left.year == right.year &&
      left.month == right.month &&
      left.day == right.day;
}

bool _isSameMinute(DateTime left, DateTime right) {
  return _isSameDay(left, right) &&
      left.hour == right.hour &&
      left.minute == right.minute;
}

DateTime _startOfDay(DateTime time) => DateTime(time.year, time.month, time.day);

DateTime _atDay(DateTime day, int hour, [int minute = 0]) =>
    DateTime(day.year, day.month, day.day, hour, minute);

String _weekdayLabel(int weekday) {
  return const ['一', '二', '三', '四', '五', '六', '日'][weekday - 1];
}

int _followUpStatusRank(String status) {
  return switch (status) {
    '待联系' => 0,
    '待跟进' => 1,
    '已联系' => 2,
    '已预约' => 3,
    _ => 4,
  };
}

Color _followUpTintFor(String status) {
  return switch (status) {
    '待联系' => AppPalette.coral,
    '待跟进' => AppPalette.gold,
    '已联系' => AppPalette.jade,
    '已预约' => AppPalette.jade,
    _ => AppPalette.softInk,
  };
}

String _nextId(String prefix, Iterable<String> ids) {
  var max = 0;
  for (final id in ids) {
    if (!id.startsWith(prefix)) {
      continue;
    }
    final value = int.tryParse(id.substring(prefix.length));
    if (value != null && value > max) {
      max = value;
    }
  }
  return '$prefix${max + 1}';
}

int _notificationId(String key) => key.hashCode & 0x7fffffff;

String _buildFollowUpScript(Customer customer, ServiceTemplate service) {
  return '${customer.name}，上次做的${service.name}差不多到复查和维护时间了。我这两天还有合适空档，要不要我先帮你留一个？';
}

String _buildVisitSummary({
  required String serviceName,
  required int revisitDays,
  required String appointmentNote,
  required String visitNote,
  required int packageDeductCount,
  required double storedValueDeduct,
}) {
  final details = <String>[];
  if (packageDeductCount > 0) {
    details.add('扣次 $packageDeductCount 次');
  }
  if (storedValueDeduct > 0) {
    details.add('扣储值 ${_formatCurrency(storedValueDeduct)}');
  }
  if (appointmentNote.trim().isNotEmpty) {
    details.add('预约备注：${appointmentNote.trim()}');
  }
  if (visitNote.trim().isNotEmpty) {
    details.add('到店记录：${visitNote.trim()}');
  }
  final detailSuffix = details.isEmpty ? '' : '；${details.join('；')}';
  return '$serviceName 已完成，建议 $revisitDays 天后回访$detailSuffix。';
}

int? _parseLeadingInt(String value) {
  final match = RegExp(r'-?\d+').firstMatch(value);
  return match == null ? null : int.tryParse(match.group(0)!);
}

double? _parseCurrencyValue(String value) {
  final normalized = value.replaceAll(',', '');
  final match = RegExp(r'-?\d+(\.\d+)?').firstMatch(normalized);
  return match == null ? null : double.tryParse(match.group(0)!);
}

String _formatCurrency(double value) {
  final normalized = value < 0 ? 0 : value;
  final cents = normalized.round();
  final text = cents.toString();
  final buffer = StringBuffer();
  for (var index = 0; index < text.length; index++) {
    final reverseIndex = text.length - index;
    buffer.write(text[index]);
    if (reverseIndex > 1 && reverseIndex % 3 == 1) {
      buffer.write(',');
    }
  }
  return '¥$buffer';
}

List<ServiceTemplate> _seedServices() {
  return const [
    ServiceTemplate(
      id: 's1',
      name: '单色美甲 + 卸甲',
      priceLabel: '¥268',
      durationMinutes: 90,
      revisitDays: 14,
      highlightColor: AppPalette.jade,
    ),
    ServiceTemplate(
      id: 's2',
      name: '日式美睫补睫',
      priceLabel: '¥298',
      durationMinutes: 75,
      revisitDays: 20,
      highlightColor: AppPalette.coral,
    ),
    ServiceTemplate(
      id: 's3',
      name: '皮肤管理深层补水',
      priceLabel: '¥398',
      durationMinutes: 60,
      revisitDays: 14,
      highlightColor: AppPalette.gold,
    ),
  ];
}

List<Customer> _seedCustomers(DateTime referenceDate) {
  return [
    Customer(
      id: 'c1',
      name: '林可可',
      phone: '13800000001',
      wechatNote: '微信备注：奶茶色偏好',
      packageStatus: '高频复购',
      packageName: '单色美甲次卡',
      remainingCount: '余 5 次',
      balance: '¥1,280',
      expireAt: referenceDate.add(const Duration(days: 19)),
      lastVisitAt: referenceDate.subtract(const Duration(days: 7)),
      nextVisitAt: _atDay(referenceDate, 14, 30),
      notes: '偏爱奶茶、杏仁、低饱和色系；做卸甲时手指偏敏感，尽量缩短打磨时间；生日在 7 月，适合月底前提前提醒预约。',
      tags: const ['偏爱低饱和', '卸甲敏感', '生日月可提醒'],
      recentVisits: [
        VisitRecord(
          dateAt: referenceDate.subtract(const Duration(days: 7)),
          amount: '¥268',
          summary: '单色美甲一次，扣次卡 1 次，离店前已口头确认两周后补做。',
        ),
        VisitRecord(
          dateAt: referenceDate.subtract(const Duration(days: 21)),
          amount: '¥0',
          summary: '次卡补做，搭配简单跳色，未使用储值。',
        ),
      ],
      lastAction: '等待今天 14:30 到店',
    ),
    Customer(
      id: 'c2',
      name: '唐予安',
      phone: '13800000002',
      wechatNote: '微信备注：周末优先',
      packageStatus: '待回访',
      packageName: '日式补睫次卡',
      remainingCount: '余 2 次',
      balance: '¥860',
      expireAt: referenceDate.add(const Duration(days: 5)),
      lastVisitAt: referenceDate.subtract(const Duration(days: 25)),
      nextVisitAt: referenceDate.add(const Duration(days: 3, hours: 15)),
      notes: '通常只约周末下午；对浓密款接受度高，但介意胶水味道；上次补睫后 20 天未回店，建议优先联系。',
      tags: const ['周末约', '浓密款', '待回访'],
      recentVisits: [
        VisitRecord(
          dateAt: referenceDate.subtract(const Duration(days: 25)),
          amount: '¥0',
          summary: '补睫一次，扣次卡 1 次，建议 18-20 天后回访。',
        ),
      ],
      lastAction: '等待本周回访确认时间',
    ),
    Customer(
      id: 'c3',
      name: '周雯',
      phone: '13800000003',
      wechatNote: '微信备注：怕冷提前开毯',
      packageStatus: '储值充足',
      packageName: '皮肤管理储值',
      remainingCount: '余 ¥2,360',
      balance: '¥2,360',
      expireAt: referenceDate.add(const Duration(days: 93)),
      lastVisitAt: referenceDate.subtract(const Duration(days: 14)),
      nextVisitAt: _atDay(referenceDate, 17, 0),
      notes: '护理时怕冷，进房前先开电热毯；每次结束后更容易接受预约下次。',
      tags: const ['怕冷', '愿意储值'],
      recentVisits: [
        VisitRecord(
          dateAt: referenceDate.subtract(const Duration(days: 14)),
          amount: '¥398',
          summary: '储值消费 398 元，预约了本周复诊护理。',
        ),
      ],
      lastAction: '等待今日护理到店',
    ),
    Customer(
      id: 'c4',
      name: '陈粒',
      phone: '13800000004',
      wechatNote: '微信备注：卡快到期',
      packageStatus: '待跟进',
      packageName: '睫毛护理次卡',
      remainingCount: '余 2 次',
      balance: '¥0',
      expireAt: referenceDate.add(const Duration(days: 3)),
      lastVisitAt: referenceDate.subtract(const Duration(days: 17)),
      nextVisitAt: null,
      notes: '次卡快到期，适合优先提醒安排本周空档。',
      tags: const ['次卡将到期', '适合本周约'],
      recentVisits: [
        VisitRecord(
          dateAt: referenceDate.subtract(const Duration(days: 17)),
          amount: '¥0',
          summary: '睫毛护理一次，卡内剩余 2 次。',
        ),
      ],
      lastAction: '等待再次确认时间',
    ),
  ];
}

List<AppointmentEntry> _seedAppointments(
  DateTime referenceDate,
  List<ServiceTemplate> services,
  List<Customer> customers,
) {
  final nail = services.firstWhere((item) => item.id == 's1');
  final lashes = services.firstWhere((item) => item.id == 's2');
  final skincare = services.firstWhere((item) => item.id == 's3');
  final c1 = customers.firstWhere((item) => item.id == 'c1');
  final c2 = customers.firstWhere((item) => item.id == 'c2');
  final c3 = customers.firstWhere((item) => item.id == 'c3');

  return [
    AppointmentEntry(
      id: 'a1',
      customerId: c1.id,
      customerName: c1.name,
      serviceId: nail.id,
      serviceName: nail.name,
      colorValue: nail.highlightColor.toARGB32(),
      staffName: '店主本人',
      startAt: _atDay(referenceDate, 9, 30),
      durationMinutes: nail.durationMinutes,
      status: '已到店',
      note: '偏爱杏仁奶茶色',
    ),
    AppointmentEntry(
      id: 'a2',
      customerId: c2.id,
      customerName: c2.name,
      serviceId: lashes.id,
      serviceName: lashes.name,
      colorValue: lashes.highlightColor.toARGB32(),
      staffName: '店主本人',
      startAt: _atDay(referenceDate, 11, 30),
      durationMinutes: lashes.durationMinutes,
      status: '待到店',
      note: '补睫后提醒下次预约',
    ),
    AppointmentEntry(
      id: 'a3',
      customerId: c3.id,
      customerName: c3.name,
      serviceId: skincare.id,
      serviceName: skincare.name,
      colorValue: skincare.highlightColor.toARGB32(),
      staffName: '店主本人',
      startAt: _atDay(referenceDate, 14, 30),
      durationMinutes: skincare.durationMinutes,
      status: '待到店',
      note: '进房前提前开电热毯',
    ),
  ];
}

List<FollowUpTask> _seedFollowUps(
  DateTime referenceDate,
  List<ServiceTemplate> services,
  List<Customer> customers,
) {
  final lashes = services.firstWhere((item) => item.id == 's2');
  final skincare = services.firstWhere((item) => item.id == 's3');
  final c2 = customers.firstWhere((item) => item.id == 'c2');
  final c3 = customers.firstWhere((item) => item.id == 'c3');
  final c4 = customers.firstWhere((item) => item.id == 'c4');

  return [
    FollowUpTask(
      id: 'f1',
      customerId: c2.id,
      customerName: c2.name,
      serviceId: lashes.id,
      serviceName: lashes.name,
      dueAt: referenceDate,
      status: '待联系',
      reason: '上次补睫后已过 24 天，还没有新预约。',
      script: '予安，前阵子的睫毛现在差不多到补的时间了。我这周六下午还有两个空档，要不要我先帮你留一个？',
      colorValue: AppPalette.coral.toARGB32(),
      lastNote: '',
    ),
    FollowUpTask(
      id: 'f2',
      customerId: c4.id,
      customerName: c4.name,
      serviceId: lashes.id,
      serviceName: '睫毛护理次卡',
      dueAt: referenceDate.add(const Duration(days: 1)),
      status: '待跟进',
      reason: '次卡剩余 2 次，3 天后到期，适合提醒她本周安排。',
      script: '陈粒，你的护理次卡还剩 2 次，这周末前都可以安排，顺便提醒你卡会在 3 天后到期，我可以帮你排一下最近的空档。',
      colorValue: AppPalette.gold.toARGB32(),
      lastNote: '客户说今晚看下时间。',
    ),
    FollowUpTask(
      id: 'f3',
      customerId: c3.id,
      customerName: c3.name,
      serviceId: skincare.id,
      serviceName: skincare.name,
      dueAt: referenceDate.add(const Duration(days: 2)),
      status: '已联系',
      reason: '储值余额还够 1 次疗程，客户说下周再确认时间。',
      script: '周雯，上次你提到下周看看时间，我先提醒你一下，最近晚上的档期比较快满，如果你定好了我这边可以先留。',
      colorValue: AppPalette.jade.toARGB32(),
      lastNote: '客户说做完本次护理后再定下次。',
    ),
  ];
}
