import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';

String assignmentDirectionsAddress(Assignment assignment) {
  final address = assignment.address.trim();
  if (address.isNotEmpty) return address;
  return assignment.companyLocation.trim();
}

Future<void> openAssignmentDirections(
  BuildContext context,
  Assignment assignment,
) async {
  final address = assignmentDirectionsAddress(assignment);
  if (address.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Esta asignación no tiene una dirección disponible.'),
      ),
    );
    return;
  }

  final uri = Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': address,
    'travelmode': 'driving',
  });

  final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('No se pudo abrir una aplicación de mapas.'),
      ),
    );
  }
}
