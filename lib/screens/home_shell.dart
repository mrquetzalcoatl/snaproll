import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/config.dart';
import '../core/directions.dart';
import '../core/format.dart';
import '../core/notification_service.dart';
import '../core/location_service.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../widgets/assignment_card.dart';
import '../widgets/common.dart';
import 'assignment_detail_screen.dart';
import 'change_password_sheet.dart';
import 'create_assignment_sheet.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    NotificationService.instance.setOpenHandler(_openFromNotification);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _prepareNotifications();
      _checkLocation();
    });
  }

  Future<void> _prepareNotifications() async {
    if (!mounted) return;
    final state = context.read<AppState>();
    if (state.notificationSettings.enabled &&
        !state.notificationSettings.permissionAsked) {
      await state.requestNotificationPermission();
    }
  }

  Future<void> _checkLocation({bool request = false}) async {
    if (!mounted) return;
    final state = context.read<AppState>();
    final access = await state.refreshLocationAccess(request: request);
    if (access == LocationAccess.granted) {
      state.reportLocation();
    }
  }

  /// Abre el trabajo tocado en una notificación. Si la app aún no tiene
  /// sesión, el aviso queda pendiente y se abre al iniciar sesión.
  void _openFromNotification(int assignmentId) {
    if (!mounted) {
      NotificationService.instance.rememberPending(assignmentId);
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AssignmentDetailScreen(assignmentId: assignmentId),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final locationBlocked = state.locationChecked && state.locationAccess != LocationAccess.granted;

    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          IndexedStack(
            index: _index,
            children: [
              AssignmentsTab(onSeeAll: () => setState(() => _index = 1)),
              const AllAssignmentsTab(),
              const HistoryTab(),
              const ProfileTab(),
            ],
          ),
          if (locationBlocked)
            Positioned.fill(
              child: _LocationRequiredGate(
                access: state.locationAccess,
                onRetry: () => _checkLocation(request: true),
                onOpenSettings: () async {
                  if (state.locationAccess == LocationAccess.serviceDisabled) {
                    await state.openLocationSettings();
                  } else {
                    await state.openAppSettings();
                  }
                  if (mounted) _checkLocation();
                },
                onLogout: () => context.read<AppState>().logout(),
              ),
            ),
        ],
      ),
      bottomNavigationBar: locationBlocked
          ? null
          : _WorkerTabBar(
              index: _index,
              onSelect: (index) => setState(() => _index = index),
              onCreate: _openCreate,
            ),
    );
  }

  Future<void> _openCreate() async {
    final state = context.read<AppState>();
    final created = await showCreateAssignmentSheet(context);

    if (created == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Asignación creada y agregada a tu bandeja.'),
        ),
      );
      await state.refreshAssignments();
    }
  }
}

/* -------------------------------------------------------------------------
 * Barra inferior del trabajador
 * ---------------------------------------------------------------------- */

class _WorkerTabBar extends StatelessWidget {
  const _WorkerTabBar({
    required this.index,
    required this.onSelect,
    required this.onCreate,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.none,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.98),
        border: const Border(top: BorderSide(color: SrColors.line)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140A0F10),
            blurRadius: 20,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _BarItem(
                  icon: Icons.wb_sunny_outlined,
                  activeIcon: Icons.wb_sunny_rounded,
                  label: 'Hoy',
                  selected: index == 0,
                  onTap: () => onSelect(0),
                ),
              ),
              Expanded(
                child: _BarItem(
                  icon: Icons.assignment_outlined,
                  activeIcon: Icons.assignment_rounded,
                  label: 'Tareas',
                  selected: index == 1,
                  onTap: () => onSelect(1),
                ),
              ),
              SizedBox(width: 66, child: _CreateButton(onTap: onCreate)),
              Expanded(
                child: _BarItem(
                  icon: Icons.history_rounded,
                  activeIcon: Icons.history_toggle_off_rounded,
                  label: 'Historial',
                  selected: index == 2,
                  onTap: () => onSelect(2),
                ),
              ),
              Expanded(
                child: _BarItem(
                  icon: Icons.person_outline_rounded,
                  activeIcon: Icons.person_rounded,
                  label: 'Perfil',
                  selected: index == 3,
                  onTap: () => onSelect(3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarItem extends StatelessWidget {
  const _BarItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? SrColors.orange : SrColors.muted;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 7, bottom: 7),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? activeIcon : icon, size: 21, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocationRequiredGate extends StatelessWidget {
  const _LocationRequiredGate({
    required this.access,
    required this.onRetry,
    required this.onOpenSettings,
    required this.onLogout,
  });

  final LocationAccess access;
  final Future<void> Function() onRetry;
  final Future<void> Function() onOpenSettings;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final serviceOff = access == LocationAccess.serviceDisabled;
    final deniedForever = access == LocationAccess.deniedForever;
    final title = serviceOff
        ? 'Activa la ubicaci?n'
        : 'Ubicaci?n obligatoria';
    final message = serviceOff
        ? 'El GPS/ubicaci?n del tel?fono est? apagado. Act?valo para continuar. La ubicaci?n es obligatoria por seguridad.'
        : deniedForever
            ? 'El permiso de ubicaci?n fue denegado. Act?valo en ajustes para continuar. La ubicaci?n es obligatoria por seguridad.'
            : 'Debes permitir la ubicaci?n para usar SnapRoll. La app registra tu ubicaci?n peri?dicamente por seguridad, incluso cuando no la est?s usando.';

    return Container(
      color: SrColors.ink.withValues(alpha: 0.94),
      padding: const EdgeInsets.all(24),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: SrColors.orange.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.location_on_rounded, color: SrColors.orange, size: 34),
                  ),
                  const SizedBox(height: 16),
                  Text(title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: SrColors.ink)),
                  const SizedBox(height: 10),
                  Text(message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13, color: SrColors.muted, height: 1.45)),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.my_location_rounded),
                      label: Text(serviceOff ? 'Ya activ? el GPS' : 'Permitir ubicaci?n'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: OutlinedButton.icon(
                      onPressed: onOpenSettings,
                      icon: const Icon(Icons.settings_outlined),
                      label: Text(serviceOff ? 'Abrir ajustes de ubicaci?n' : 'Abrir ajustes de la app'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: onLogout,
                    child: const Text('Cerrar sesi?n'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CreateButton extends StatelessWidget {
  const _CreateButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(0, -12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: SrColors.orange,
            shape: const CircleBorder(),
            elevation: 6,
            shadowColor: SrColors.orange.withValues(alpha: 0.45),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: SrColors.bg, width: 3),
                ),
                child: const Icon(
                  Icons.add_task_rounded,
                  color: Colors.white,
                  size: 23,
                ),
              ),
            ),
          ),
          const SizedBox(height: 1),
          const Text(
            'Crear\nasignación',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 8.5,
              height: 1.05,
              fontWeight: FontWeight.w600,
              color: SrColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Hoy · Asignaciones activas
 * ---------------------------------------------------------------------- */

class AssignmentsTab extends StatefulWidget {
  const AssignmentsTab({super.key, this.onSeeAll});

  final VoidCallback? onSeeAll;

  @override
  State<AssignmentsTab> createState() => _AssignmentsTabState();
}

class _AssignmentsTabState extends State<AssignmentsTab> {
  int? _selectedNextId;

  void _showJobSelector(BuildContext context, List<Assignment> open) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: SrColors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.swap_horiz_rounded, color: SrColors.orange, size: 22),
                  const SizedBox(width: 8),
                  const Text(
                    'Elegir Siguiente Trabajo',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: SrColors.ink,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const Text(
                'Selecciona la asignación que deseas destacar en tu tarjeta principal de hoy:',
                style: TextStyle(fontSize: 12.5, color: SrColors.muted),
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.5,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: open.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = open[index];
                    final isSelected = (_selectedNextId == item.id) ||
                        (_selectedNextId == null && index == 0);
                    return InkWell(
                      onTap: () {
                        setState(() => _selectedNextId = item.id);
                        Navigator.pop(context);
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? SrColors.orange.withValues(alpha: 0.08)
                              : SrColors.bg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected ? SrColors.orange : SrColors.line,
                            width: isSelected ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isSelected
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                              color: isSelected ? SrColors.orange : SrColors.muted,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: isSelected ? SrColors.orange : SrColors.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.companyName.isNotEmpty
                                        ? '${item.companyName} · ${item.statusLabel}'
                                        : item.statusLabel,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: SrColors.muted,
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
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    final open = [...state.openWork]
      ..sort((a, b) {
        final left = a.dueDate ?? '9999-99-99';
        final right = b.dueDate ?? '9999-99-99';
        return left.compareTo(right);
      });

    final next = open.isEmpty
        ? null
        : (_selectedNextId != null && open.any((a) => a.id == _selectedNextId))
            ? open.firstWhere((a) => a.id == _selectedNextId)
            : open.first;

    final inProcess = open.where((a) => a.status == 'en_proceso').length;
    final overdue = open.where((a) => isOverdue(a.dueDate)).length;
    final waiting = state.summary.waiting;

    return RefreshIndicator(
      onRefresh: state.refreshAssignments,
      color: SrColors.orange,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PageHeader(
                      padding: EdgeInsets.zero,
                      eyebrow: formatLongToday(),
                      title: user == null
                          ? 'Hola'
                          : '${_greeting()}, ${firstNameOf(user.name)}',
                      subtitle: open.isEmpty
                          ? 'No tienes trabajos abiertos. Buen día.'
                          : open.length == 1
                          ? 'Tienes 1 trabajo abierto.'
                          : 'Tienes ${open.length} trabajos abiertos.',
                      trailing: user == null
                          ? null
                          : InitialsAvatar(
                              name: user.name,
                              radius: 22,
                              imageUrl: state.avatarUrl,
                              borderColor: Colors.white,
                              borderWidth: 2,
                            ),
                    ),
                    if (state.assignmentsError != null) ...[
                      const SizedBox(height: 14),
                      ErrorBanner(
                        message: state.assignmentsError!,
                        onRetry: state.refreshAssignments,
                      ),
                    ],
                    if (next != null) ...[
                      const SizedBox(height: 16),
                      _NextJobHero(
                        assignment: next,
                        totalCount: open.length,
                        onOpen: () => _openDetail(context, next),
                        onDirections: () =>
                            openAssignmentDirections(context, next),
                        onChangeJob: open.length > 1
                            ? () => _showJobSelector(context, open)
                            : null,
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: KpiTile(
                            icon: Icons.assignment_outlined,
                            value: open.length,
                            label: 'Abiertos',
                            color: SrColors.info,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: KpiTile(
                            icon: overdue > 0
                                ? Icons.error_outline_rounded
                                : Icons.check_circle_outline_rounded,
                            value: overdue,
                            label: 'Vencidos',
                            color: overdue > 0
                                ? SrColors.danger
                                : SrColors.success,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: KpiTile(
                            icon: Icons.send_outlined,
                            value: waiting,
                            label: 'Por revisar',
                            color: SrColors.orange,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: KpiTile(
                            icon: Icons.sync_rounded,
                            value: inProcess,
                            label: 'En proceso',
                            color: SrColors.teal,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (open.isNotEmpty)
                      SectionTitle(
                        title: 'Tu día',
                        action: TextButton(
                          onPressed: widget.onSeeAll,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            minimumSize: const Size(0, 0),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Ver todas',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              SizedBox(width: 2),
                              Icon(Icons.chevron_right_rounded, size: 16),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          ),
          if (state.loadingAssignments && state.assignments.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingBlock(label: 'Cargando asignaciones.'),
            )
          else if (open.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SrCard(
                  child: EmptyState(
                    icon: Icons.task_alt_rounded,
                    title: 'Todo al día',
                    message: 'No tienes trabajos pendientes. Si surge algo, repórtalo con el botón +.',
                    action: OutlinedButton.icon(
                      onPressed: state.refreshAssignments,
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Actualizar'),
                    ),
                  ),
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: open.length,
              itemBuilder: (context, index) {
                final assignment = open[index];
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: _DayCard(
                    assignment: assignment,
                    onTap: () => _openDetail(context, assignment),
                  ),
                );
              },
            ),
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: _OfflineCard(),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
    );
  }

  static String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Buenos días';
    if (hour < 19) return 'Buenas tardes';
    return 'Buenas noches';
  }

  static void _openDetail(BuildContext context, Assignment assignment) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AssignmentDetailScreen(assignmentId: assignment.id),
      ),
    );
  }
}

class _NextJobHero extends StatelessWidget {
  const _NextJobHero({
    required this.assignment,
    required this.onOpen,
    required this.onDirections,
    this.onChangeJob,
    this.totalCount = 1,
  });

  final Assignment assignment;
  final VoidCallback onOpen;
  final VoidCallback onDirections;
  final VoidCallback? onChangeJob;
  final int totalCount;

  @override
  Widget build(BuildContext context) {
    final overdue = isOverdue(assignment.dueDate);
    final company = assignment.companyName.isNotEmpty
        ? assignment.companyName
        : assignment.typeLabel;
    final location = assignment.companyLocation;

    return GestureDetector(
      onLongPress: onChangeJob,
      child: Container(
        decoration: BoxDecoration(
          gradient: SrColors.heroGradient,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: SrColors.heroStart.withValues(alpha: 0.24),
              blurRadius: 26,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned(
              right: -58,
              top: -66,
              child: Container(
                width: 190,
                height: 190,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0.16),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(17),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        overdue ? 'ATENCIαN · VENCIDA' : 'SIGUIENTE TRABAJO',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: Color(0xFF8FF1F7),
                        ),
                      ),
                      if (onChangeJob != null)
                        InkWell(
                          onTap: onChangeJob,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.swap_horiz_rounded,
                                  color: Colors.white,
                                  size: 13,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Cambiar',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                Text(
                  assignment.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 5),
                _HeroLine(
                  icon: Icons.business_rounded,
                  text: location.isEmpty ? company : '$company · $location',
                ),
                if (assignment.address.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _HeroLine(
                    icon: Icons.place_outlined,
                    text: assignment.address,
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 7,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _HeroChip(
                      label: assignment.statusLabel,
                      dotColor: Colors.white,
                    ),
                    PriorityDot(priority: assignment.priority, light: true),
                    _HeroChip(
                      icon: Icons.schedule_rounded,
                      label: dueLabel(assignment.dueDate),
                      warn: overdue,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: onOpen,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 43),
                          backgroundColor: SrColors.orange,
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                        label: const Text('Abrir trabajo'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onDirections,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 43),
                          foregroundColor: Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: 0.12),
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.26),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: const Icon(Icons.map_outlined, size: 16),
                        label: const Text('Cómo llegar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
}

class _HeroLine extends StatelessWidget {
  const _HeroLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 13.5, color: Colors.white.withValues(alpha: 0.8)),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({
    required this.label,
    this.icon,
    this.dotColor,
    this.warn = false,
  });

  final String label;
  final IconData? icon;
  final Color? dotColor;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: warn
            ? const Color(0xFFFFE0D8)
            : Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          if (icon != null) ...[
            Icon(icon, size: 12, color: warn ? SrColors.danger : Colors.white),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: warn ? SrColors.danger : Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.assignment, required this.onTap});

  final Assignment assignment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final overdue = isOverdue(assignment.dueDate);
    final company = assignment.companyName.isNotEmpty
        ? assignment.companyName
        : assignment.typeLabel;
    final location = assignment.companyLocation;
    final address = assignment.address.isNotEmpty
        ? assignment.address
        : location;

    return SrCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  assignment.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: assignment.statusLabel,
                color: statusColor(assignment.status),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            location.isEmpty ? company : '$company · $location',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              color: SrColors.muted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              const Icon(
                Icons.place_outlined,
                size: 14,
                color: SrColors.mutedSoft,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  address.isEmpty ? 'Sin dirección' : address,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.2,
                    color: SrColors.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                dueLabel(assignment.dueDate),
                style: TextStyle(
                  fontSize: 10.8,
                  color: overdue ? SrColors.danger : SrColors.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OfflineCard extends StatelessWidget {
  const _OfflineCard();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pending = state.pendingCount;
    final syncing = state.syncing;
    final online = !state.isOffline;

    final String title;
    final String subtitle;
    final String pill;
    final IconData icon;
    final Color color;

    if (syncing) {
      title = 'Sincronizando cambios.';
      subtitle = 'Estamos enviando lo que quedó guardado en el teléfono.';
      pill = 'Enviando';
      icon = Icons.sync_rounded;
      color = SrColors.info;
    } else if (pending > 0) {
      title = pending == 1 ? '1 envío en espera' : '$pending envíos en espera';
      subtitle = online
          ? 'Se están enviando ahora. Si no hay señal, se reintentará solo.'
          : 'Están guardados en el teléfono. Se enviarán solos cuando vuelva internet.';
      pill = 'En espera';
      icon = Icons.cloud_upload_outlined;
      color = SrColors.warning;
    } else if (!online) {
      title = 'Sin conexión';
      subtitle = 'Estás viendo las asignaciones guardadas. Los cambios se enviarán al recuperar señal.';
      pill = 'Sin señal';
      icon = Icons.cloud_off_outlined;
      color = SrColors.warning;
    } else {
      title = 'Todo sincronizado';
      subtitle = state.lastSyncAt == null
          ? 'Las asignaciones se actualizan solas cada 15 segundos.'
          : 'Θltima actualización: ${formatClock(state.lastSyncAt)}. Se revisa cada 15 segundos.';
      pill = 'En línea';
      icon = Icons.cloud_done_outlined;
      color = SrColors.success;
    }

    return SrCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SoftIcon(icon: icon, color: color, size: 38, radius: 11),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    StatusPill(label: pill, color: color),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11.3,
                    color: SrColors.muted,
                    height: 1.45,
                  ),
                ),
                if (state.syncError != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    state.syncError!,
                    style: const TextStyle(
                      fontSize: 10.8,
                      color: SrColors.danger,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Todas las asignaciones
 * ---------------------------------------------------------------------- */

class AllAssignmentsTab extends StatefulWidget {
  const AllAssignmentsTab({super.key});

  @override
  State<AllAssignmentsTab> createState() => _AllAssignmentsTabState();
}

class _AllAssignmentsTabState extends State<AllAssignmentsTab> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final open = state.openWork;
    final history = state.history;
    final items = _tab == 0 ? open : history;

    return RefreshIndicator(
      onRefresh: state.refreshAssignments,
      color: SrColors.orange,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PageHeader(
                    eyebrow: 'Mi trabajo',
                    title: 'Asignaciones',
                    subtitle: 'Solo ves lo que tienes asignado.',
                  ),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SegmentedTabs(
                      labels: [
                        'Abiertas ${open.length}',
                        'Historial ${history.length}',
                      ],
                      selected: _tab,
                      onChanged: (value) => setState(() => _tab = value),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
              ),
            ),
          ),
          if (state.loadingAssignments && state.assignments.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingBlock(label: 'Cargando asignaciones.'),
            )
          else if (items.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SrCard(
                  child: EmptyState(
                    icon: _tab == 0
                        ? Icons.task_alt_rounded
                        : Icons.history_toggle_off_rounded,
                    title: _tab == 0 ? 'Nada abierto' : 'Sin historial',
                    message: _tab == 0
                        ? 'No tienes trabajos pendientes por ahora.'
                        : 'Aquí aparecerán los trabajos que ya reportaste.',
                  ),
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (context, index) {
                final assignment = items[index];
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: AssignmentCard(
                    assignment: assignment,
                    showUpdated: _tab == 1,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            AssignmentDetailScreen(assignmentId: assignment.id),
                      ),
                    ),
                  ),
                );
              },
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Historial
 * ---------------------------------------------------------------------- */

class HistoryTab extends StatelessWidget {
  const HistoryTab({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final history = [...state.history]
      ..sort((a, b) {
        final left = a.dueDate ?? a.updatedAt ?? a.createdAt ?? '';
        final right = b.dueDate ?? b.updatedAt ?? b.createdAt ?? '';
        return right.compareTo(left);
      });
    final done = history.where((item) => item.isDone).length;

    return RefreshIndicator(
      onRefresh: state.refreshAssignments,
      color: SrColors.orange,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: PageHeader(
                eyebrow: 'Mi trabajo',
                title: 'Historial',
                subtitle:
                    '${history.length} trabajos reportados · $done finalizados.',
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
          if (state.loadingAssignments && state.assignments.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingBlock(label: 'Cargando historial.'),
            )
          else if (history.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SrCard(
                  child: EmptyState(
                    icon: Icons.history_rounded,
                    title: 'Sin historial todavía',
                    message: 'Cuando reportes tu primer trabajo aparecerá aquí con su resultado.',
                  ),
                ),
              ),
            )
          else
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SrCard(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                  child: Column(
                    children: [
                      for (var index = 0; index < history.length; index++)
                        TimelineItem(
                          title: history[index].title,
                          subtitle:
                              '${history[index].companyName.isNotEmpty ? history[index].companyName : history[index].typeLabel} · ${formatShortDate(history[index].dueDate ?? history[index].updatedAt)}${history[index].evidenceCount > 0 ? ' · ${history[index].evidenceCount} evidencias' : ''}',
                          color: statusColor(history[index].status),
                          last: index == history.length - 1,
                          trailing: StatusPill(
                            label: history[index].statusLabel,
                            color: statusColor(history[index].status),
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AssignmentDetailScreen(
                                assignmentId: history[index].id,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Perfil
 * ---------------------------------------------------------------------- */

class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> with WidgetsBindingObserver {
  bool _uploadingAvatar = false;
  bool _systemNotificationsEnabled = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshNotificationPermission();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshNotificationPermission();
    }
  }

  Future<void> _refreshNotificationPermission() async {
    final enabled = await context
        .read<AppState>()
        .areSystemNotificationsEnabled();
    if (!mounted) return;
    if (_systemNotificationsEnabled != enabled) {
      setState(() => _systemNotificationsEnabled = enabled);
    }
  }

  Future<void> _toggleNotifications(bool value) async {
    final state = context.read<AppState>();
    await state.applyNotificationSettings(
      state.notificationSettings.copyWith(enabled: value),
    );
    if (!value) return;

    await state.requestNotificationPermission();
    if (!mounted) return;
    final canAlert = await state.areSystemNotificationsEnabled();
    if (!mounted) return;
    setState(() => _systemNotificationsEnabled = canAlert);
    if (!canAlert) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Activa los avisos emergentes y el sonido del canal de SnapRoll en los ajustes del teléfono.',
          ),
        ),
      );
    }
  }

  Future<void> _testNotification() async {
    final state = context.read<AppState>();
    final allowed = await state.areSystemNotificationsEnabled();
    if (!mounted) return;
    setState(() => _systemNotificationsEnabled = allowed);

    if (!allowed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Android bloquea el canal de avisos o no permite alertas emergentes. Revisa Ajustes > Aplicaciones > SnapRoll > Notificaciones.',
          ),
        ),
      );
      return;
    }

    final shown = await state.sendTestNotification();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          shown
              ? 'Aviso de prueba enviado. Revisa tu barra de notificaciones.'
              : 'No se pudo mostrar el aviso. Revisa los permisos del teléfono.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    final host = Uri.tryParse(state.baseUrl)?.host ?? state.baseUrl;

    if (user == null) {
      return const Center(child: LoadingBlock());
    }

    final total = state.assignments.length;
    final done = state.assignments.where((item) => item.isDone).length;
    final notifications = state.notificationSettings;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PageHeader(
                  padding: EdgeInsets.zero,
                  eyebrow: 'Cuenta',
                  title: 'Mi perfil',
                ),
                const SizedBox(height: 16),
                SrCard(
                  padding: const EdgeInsets.fromLTRB(15, 15, 15, 13),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              InitialsAvatar(
                                name: user.name,
                                radius: 34,
                                imageUrl: state.avatarUrl,
                                borderColor: Colors.white,
                                borderWidth: 3,
                              ),
                              Positioned(
                                right: -3,
                                bottom: -3,
                                child: Material(
                                  color: SrColors.orange,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: _uploadingAvatar
                                        ? null
                                        : _changeAvatar,
                                    child: SizedBox(
                                      width: 31,
                                      height: 31,
                                      child: _uploadingAvatar
                                          ? const Padding(
                                              padding: EdgeInsets.all(8),
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.photo_camera_rounded,
                                              size: 16,
                                              color: Colors.white,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'Trabajador de campo',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: SrColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const StatusPill(
                            label: 'Activo',
                            color: SrColors.success,
                          ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(height: 1),
                      ),
                      _KvRow(label: 'Usuario', value: user.name),
                      _KvRow(
                        label: 'Trabajos',
                        value: '$total asignados · $done finalizados',
                      ),
                      _KvRow(
                        label: 'Θltimo acceso',
                        value: formatDate(user.lastLoginAt, withTime: true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SrCard(
                  padding: const EdgeInsets.fromLTRB(15, 14, 15, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionTitle(title: 'Este teléfono'),
                      const SizedBox(height: 8),
                      _PhoneRow(
                        icon: Icons.dns_outlined,
                        color: SrColors.teal,
                        title: 'Servidor',
                        subtitle: host,
                      ),
                      _PhoneRow(
                        icon: Icons.sync_rounded,
                        color: SrColors.success,
                        title: 'Sincronización',
                        subtitle:
                            'Todo lo pendiente se envía al recuperar señal',
                      ),
                      _PhoneRow(
                        icon: Icons.place_outlined,
                        color: SrColors.info,
                        title: 'Ubicación',
                        subtitle: 'Solo mientras tienes un trabajo abierto',
                      ),
                      _PhoneRow(
                        icon: Icons.phone_outlined,
                        color: SrColors.orange,
                        title: 'Teléfono',
                        subtitle: user.phone.isEmpty
                            ? 'Sin registrar'
                            : user.phone,
                        last: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SrCard(
                  padding: const EdgeInsets.fromLTRB(15, 14, 15, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionTitle(title: 'Avisos'),
                      const SizedBox(height: 2),
                      _AlertToggle(
                        title: 'Avisos de trabajo',
                        subtitle: 'Nuevas asignaciones y cambios de estado',
                        value: notifications.enabled,
                        onChanged: _toggleNotifications,
                      ),
                      _AlertToggle(
                        title: 'Sonido',
                        subtitle: 'Tono propio de SnapRoll',
                        value: notifications.sound,
                        enabled: notifications.enabled,
                        onChanged: (value) {
                          state.applyNotificationSettings(
                            notifications.copyWith(sound: value),
                          );
                        },
                      ),
                      _AlertToggle(
                        title: 'Vibración',
                        subtitle: 'Vibrar al recibir un aviso',
                        value: notifications.vibration,
                        enabled: notifications.enabled,
                        last: true,
                        onChanged: (value) {
                          state.applyNotificationSettings(
                            notifications.copyWith(vibration: value),
                          );
                        },
                      ),
                      if (notifications.enabled && !_systemNotificationsEnabled)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'Android bloquea el permiso o el canal no tiene prioridad alta/sonido. Revisa Ajustes > Aplicaciones > SnapRoll > Notificaciones > Avisos de trabajo.',
                            style: TextStyle(
                              fontSize: 10.9,
                              color: SrColors.danger,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: notifications.enabled
                              ? _testNotification
                              : null,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 0),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(
                            Icons.notifications_active_outlined,
                            size: 17,
                          ),
                          label: const Text(
                            'Probar aviso',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: SrColors.warningSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: SrColors.warning.withValues(alpha: 0.16),
                    ),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.key_outlined,
                        size: 18,
                        color: SrColors.warning,
                      ),
                      SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          'La contraseña la asigna el administrador. Si la olvidaste, pídele que la restablezca.',
                          style: TextStyle(
                            fontSize: 11.6,
                            color: SrColors.warning,
                            height: 1.45,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () => _changePassword(context),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('Cambiar contraseña'),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () => _logout(context),
                  style: FilledButton.styleFrom(
                    backgroundColor: SrColors.dangerSoft,
                    foregroundColor: SrColors.danger,
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text('Cerrar sesión'),
                ),
                const SizedBox(height: 20),
                Center(
                  child: Column(
                    children: [
                      const BrandMark(size: 34, withText: true, textSize: 18),
                      const SizedBox(height: 7),
                      const Text(
                        'Hecho por ${AppConfig.company}',
                        style: TextStyle(
                          fontSize: 10,
                          color: SrColors.mutedSoft,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        'Versión ${AppConfig.version}',
                        style: const TextStyle(
                          fontSize: 10,
                          color: SrColors.mutedSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 110),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _changePassword(BuildContext context) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const ChangePasswordSheet(),
    );

    if (changed == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Contraseña actualizada correctamente.')),
      );
    }
  }

  Future<void> _changeAvatar() async {
    final state = context.read<AppState>();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Cambiar foto de perfil',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Una foto clara ayuda al administrador a identificarte.',
                style: TextStyle(fontSize: 12, color: SrColors.muted),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.pop(sheetContext, ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Tomar una foto'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.pop(sheetContext, ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Elegir de la galería'),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null) return;

    XFile? photo;
    try {
      photo = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
        preferredCameraDevice: CameraDevice.front,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo abrir la cámara o la galería.'),
        ),
      );
      return;
    }

    if (photo == null) return;

    setState(() => _uploadingAvatar = true);
    try {
      await state.uploadAvatar(filePath: photo.path, fileName: photo.name);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto de perfil actualizada.')),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo actualizar la foto de perfil.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _logout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('¿Quieres salir de tu cuenta en este dispositivo?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: SrColors.danger,
              minimumSize: const Size(0, 44),
            ),
            child: const Text('Salir'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await context.read<AppState>().logout();
    }
  }
}

class _KvRow extends StatelessWidget {
  const _KvRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: SrColors.muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12.2,
                fontWeight: FontWeight.w500,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertToggle extends StatelessWidget {
  const _AlertToggle({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.last = false,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: SrColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: enabled ? SrColors.text : SrColors.mutedSoft,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 10.8, color: SrColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch.adaptive(
            value: value,
            onChanged: enabled ? onChanged : null,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ],
      ),
    );
  }
}

class _PhoneRow extends StatelessWidget {
  const _PhoneRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.last = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: SrColors.line)),
      ),
      child: Row(
        children: [
          SoftIcon(icon: icon, color: color, size: 35, radius: 10),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.8, color: SrColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

