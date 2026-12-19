import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import 'common.dart';

class AssignmentCard extends StatelessWidget {
  const AssignmentCard({
    super.key,
    required this.assignment,
    this.onTap,
    this.showUpdated = false,
  });

  final Assignment assignment;
  final VoidCallback? onTap;
  final bool showUpdated;

  @override
  Widget build(BuildContext context) {
    final accent = typeColor(assignment.type);
    final overdue = assignment.isOpenWork && isOverdue(assignment.dueDate);
    final due = dueLabel(assignment.dueDate);

    return SrCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 5,
                height: 55,
                decoration: BoxDecoration(
                  color: overdue ? SrColors.danger : accent,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(typeIcon(assignment.type), color: accent, size: 21),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      assignment.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.8,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.business_rounded,
                          size: 13,
                          color: SrColors.mutedSoft,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            assignment.companyName.isEmpty
                                ? assignment.typeLabel
                                : assignment.companyName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: SrColors.muted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: assignment.statusLabel,
                color: statusColor(assignment.status),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: overdue
                  ? SrColors.danger.withValues(alpha: 0.07)
                  : SrColors.bg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.place_outlined,
                  size: 15,
                  color: overdue ? SrColors.danger : SrColors.muted,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    assignment.address.isEmpty
                        ? assignment.companyLocation
                        : assignment.address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: overdue ? SrColors.danger : SrColors.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  due,
                  style: TextStyle(
                    fontSize: 11,
                    color: overdue ? SrColors.danger : SrColors.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _Meta(
                icon: Icons.photo_library_outlined,
                label: '${assignment.evidenceCount}',
              ),
              const SizedBox(width: 12),
              _Meta(
                icon: Icons.description_outlined,
                label: '${assignment.reportCount}',
              ),
              if (assignment.pendingSync) ...[
                const SizedBox(width: 12),
                const Icon(
                  Icons.cloud_upload_outlined,
                  size: 14,
                  color: SrColors.warning,
                ),
                const SizedBox(width: 4),
                const Text(
                  'En espera',
                  style: TextStyle(
                    fontSize: 10.8,
                    color: SrColors.warning,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const Spacer(),
              PriorityDot(priority: assignment.priority),
              const SizedBox(width: 8),
              const Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: SrColors.orange,
              ),
              if (showUpdated && assignment.updatedAt != null) ...[
                const SizedBox(width: 8),
                Text(
                  relativeTime(assignment.updatedAt),
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: SrColors.mutedSoft,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: SrColors.muted),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            color: SrColors.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
